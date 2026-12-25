# Changelog

User-visible changes to Oort NX and its Arcane base (formerly NX Library) are recorded here. Entries are grouped by release, with the newest first. Engine changes also have their own [upgrade notes](docs/history/engine-upgrades/README.md).

## Unreleased

### Added

- On Windows and Linux, go back to your library while a game runs: press B on the launch screen. The running game is marked, and its first button is **Resume**, beside **Close Game**. While Steam prepares a game, the first button is **Cancel**. Starting another game, quitting, changing profile, turning Steam off or removing the running game asks you to close it first.
- On Windows and Linux, a game's page has a **Mods** row. It opens the mods folder the game declares, says when that folder does not exist yet, or says that the source does not support mods.
- On Windows and Linux, Oort NX is now also in German, Spanish, Italian, Brazilian Portuguese and Simplified Chinese. It opens in your computer's language when it has it. **Settings → General → App language** lists them all.
- On a Linux computer without a Chinese font, Oort NX draws its own Simplified Chinese texts with a font it carries. Game names still need one: the `.deb` recommends it.
- When no person has read the translation you are using, **App language** says it was translated by AI, on Mac, Windows and Linux. **Report a translation error** opens a form on GitHub with only the language filled in; Oort NX sends nothing by itself.
- The Windows installer speaks the seven languages and follows Windows. On Linux, the app menu describes Oort NX in your language.

### Changed

- On Windows and Linux, Oort NX makes no sound while another window is in front.
- On Windows and Linux, when a game's play time cannot be saved, Oort NX says so and shows no time for it. If the game also stopped with an error, the same message says it and opens its log.
- On Windows and Linux, choosing a program, a folder of games, a game's file or a picture now opens one page in two columns: the places of your computer on the left (Start menu, Desktop, Downloads, applications, each drive), the folder on the right. You can search the folder, show hidden files, open it in Explorer or Files and come back to the same place. An empty folder, a refused one and a drive that was unplugged each say so, with a way out. Past 4,000 names the page says that some are missing, and a search finds them.
- On Linux, an installed application shows by its own name when you choose a program, Flatpak ones included, and starts with the options and in the folder its menu entry gives. An entry that cannot be read, or whose program is gone, is greyed out. A Flatpak application you add has its own icon.
- On Windows, you can choose the shortcuts of the Start menu and the Desktop, or drop one on the window. The game starts with the options and in the folder the shortcut gives. Each says what it opens; one whose program is gone is greyed out, and one that opens a program on the network is refused with a sentence.
- On Windows and Linux, a Steam shortcut leads to that game in your library, without a second copy. Any other link is refused with a sentence.
- On Windows and Linux, **Choose the program** keeps the options and the game file you gave, even while the drive of the file is unplugged. Only the options of the old shortcut are replaced.
- On Windows and Linux, **Add a program** first shows the programs found on your computer: the Start menu, or your installed applications. Choose one and its page opens with the program, its options and its name filled in; nothing is added until you say so. **Browse the computer** stays below for the others. The list is read each time you open the page, and is not saved, logged or sent.
- On Windows and Linux, short questions look like the Mac's: centered, with the way back on the left, the main answer on the right and the button hints inside. An answer that loses something is never selected in advance.
- On Windows and Linux, a game's page follows the Mac's layout: the name, the buttons, what is missing, the numbers, then the description.
- On Windows and Linux, a game you have not started yet shows **Not played yet** once, instead of a dash and **Never**.
- On Windows and Linux, a game's **Options** open in a short panel beside it. **All settings** holds the rest: its settings, **Details and artwork** and **Files**, which now has **Open folder** and **Remove from the library**.
- On Windows and Linux, the library has three tabs, as on the Mac: **All games**, **Installed** and **Favorites**. **Sort and filter**, beside them or on the right stick, sorts the games and shows only those you have or have not played. When no game is left, the library says so. If the app opened on **Recently played** or **Not played yet**, it now opens on **All games** with the same games.
- On Windows and Linux, removing a program leaves time to undo, as on the Mac: it stays in the library, dimmed, until the countdown on the notice ends, 10 seconds by default. The countdown stops while you are on the notice. **Undo** is on the notice, on `Ctrl+Z`, on X held and in the activity center. Settings → Library → **Time to undo a removal** sets the time, or None.

### Fixed

- On Windows and Linux, what you played before your first profile stays with that profile, even when the computer turned off while the profile was being created.
- On Windows and Linux, **Quit** no longer closes Oort NX while a game is running or getting ready: it says which, as **Restart app** does. Closing the window still closes Oort NX.
- On Windows, **Close game** closes only the game Oort NX started. A program that was already open from the same folder, or that you open beside the game, stays open; before, it was asked to close and then ended with the game. For a Steam game, only what started after you pressed Play counts as the game. A session no longer waits for another program of the same folder to end.
- On Windows and Linux, Enter, Escape and the arrows no longer reach Oort NX while you are composing a word with a Chinese keyboard.
- On Windows and Linux, the guided setup opened from Settings and the shortcuts for the interface size no longer save the other changes you had not saved.
- On Windows and Linux, long texts go to a second line instead of being cut, in every language and down to a 760 × 480 window at the usual interface size. In a window less than 1000 pixels wide, the library shows the controller's icon without its name. The tab and the settings page you are on stay in sight, and sentences keep the word order of your language.
- On Windows and Linux, the button that goes to the tab before says **Previous tab**, so it no longer reads like **Back**.
- On Windows and Linux, Oort NX opens when the drive that holds your only game folder is not connected, and offers to look again.

### Security

- On Windows and Linux, a recompiled game can no longer make Oort open a folder outside its own.

## 0.6.4 — 2026-12-25

### Added

- The iPhone and iPad alpha sources now share this repository's portable core. The macOS and PC downloads do not include the mobile app.
- On Mac, before a Switch game starts for the first time with a controller model, **Your buttons** shows where the game's buttons are on that controller. You can turn the card off for that model.
- On Mac, the **Launch** filter in Console records Switch preparation, the save lock check, Nextendo and the wait for the game's window. The timing lines contain no name, account, token or path.
- The Android alpha joins this source tree with its local library, favourites, accent-insensitive search, controller keyboard and credits.
- Android includes the optional Oort Cloud companion sources and a synthetic build for checking the library and download flow.

### Changed

- On Mac, when you open the browser or the Finder with a controller, hold Menu (≡, + or Options) for a second to return to Oort NX. A successful Google or Nextendo sign-in can bring Oort NX back from the browser. The shortcut leaves games alone.
- On Mac, the new nxnative engine retranslates all shaders the first time you rebuild a game. In-game screenshots use ⌘⇧S or the Window menu; the controller's Capture button keeps its macOS action.
- On Mac, Play stops before changing anything when another program holds the game's save. The notice tells you to close that program and try again. A game built with this engine also refuses a second mount of the same save.
- On Mac, the update dialog shows the installed and offered versions together, tells you when activity in the cloud is blocking the update, and lets you read the full notes with your controller. It uses the notes in your language when available, or English otherwise. The dialog also tells you when there are no notes or when you’re offline.
- On Mac, **Permissions** distinguishes **Access denied**, **Check timed out** and **Folder not found**. The **Permissions after the update** notice lists what to check after migrating settings, mentions Google Drive only if configured, and opens no permission requests.
- On Mac, the **Activity center** offers **Stop refresh** and reports **Partial refresh** or **Refresh stopped**. For a failed cloud transfer, it can offer **Reconnect** or **Open Storage**, depending on the cause.
- On Mac, **View results** shows which cloud games were added, were already in your library or need review. Only rows marked **Cloud record unreadable** offer **Refresh** to rerun the library refresh.
- On Mac, after an interrupted build, **Play** stays available for a playable copy. With no playable copy but game files available, use **Restart build** or **Open Setup** if setup blocks the build. **Open log** is available only if the interrupted attempt wrote a log.
- On Mac, Add a game names the folder the app installs to (« Installs to your “Applications” folder »), instead of a long temporary path; the full path is in the tooltip.
- On Mac, the page of a game never played says **Not played yet** under Playtime, instead of « — » and « Never ».
- On Mac, the Activity center with nothing running says so, names your last game and when, and offers **Resume** it; on the first day it says what shows there and offers **Add a game**.
- On Mac, when Google Drive still limits access after Oort NX's own tries, the message says how many tries were made and when the next one runs, five minutes later, with **Try now**. A refused upload is still never repeated.
- On Mac, **Remove** leaves time to undo: the game leaves your library when the countdown on the notice ends, 10 seconds by default, and its files go to the Trash only then. The countdown stops while you are on the notice. Settings → Library → Games → **Time to undo a removal** sets the time, or None.
- On Mac, the on-screen keyboard has the letters of your Mac's keyboard: AZERTY on a French Mac, QWERTZ on a German one. **Settings → Controllers → On-screen keyboard** picks another, and a line under the keys says which.
- On Mac, **Controls → In game** names the game keys as your keyboard prints them: Z Q S D for the left stick on an AZERTY Mac, as the engine reads keys by their place. Its **Library** and **In game** tabs are in your language.
- On Mac, a tip is as wide as its sentence.
- On Mac, **Settings → Controllers** shows a card per connected controller: its drawing lights up and its sticks lean as you use it, with its player, its battery (or « ? »), USB or Bluetooth, and **Identify**. The cards fill the width for 1, 2, 4 or up to 8 controllers. A opens Players on that controller's player. The Mac keyboard has its band, or its own card when **The keyboard plays** is set to **As its own player**: the keyboard is then player 1 in games, and the controllers start at player 2.
- On Mac, a controller with player lights shows its number, from 1 to 4, while Oort NX is in front and no game runs: the saved player plan first, then the order the controllers connected. A controller read without GameController, or one of two of the same model, shows nothing.

### Fixed

- On Mac, the in-game card for missing controllers appears in your language on compatible builds started from Oort NX. Custom text in the game's `env.txt` keeps priority.
- The Android cloud check build keeps existing shared files, staging files and download sources when data placement cannot be verified.
- On Windows and Linux, the confirmation for deleting online game information shows only its own shortcuts. The page shortcuts return when the confirmation closes.
- On Windows and Linux, screen readers can identify sliders by name and value, follow preparation status, and hear the reason given in launch alerts.
- On Windows and Linux, refreshing the library announces the result to screen readers. Going up one level in the folder picker returns focus to the folder you left.
- On Mac, VoiceOver reads the name and state of settings switches and announces when an open update dialog finds that macOS is too old for the release.
- On Mac, while Controls is open from Settings, VoiceOver reads only Controls, not the settings page behind it. A screen in front keeps hidden from VoiceOver what it covers, such as the page behind a confirmation.
- On Mac, when both buttons in the Add a game discard dialog cannot fit on one row, they stack at full width. **Keep editing** stays selected above the red discard action, clear of the keyboard hints.
- On Mac, opening Storage or Cloud library settings from Activity reveals the settings page. The removal confirmation exposes just its own Remove from library action to accessibility.
- On Mac, **Import save** opens **Settings → Saves** when the library's cloud saves setting blocks the import.
- On Mac, **Free up space** looks once more at game files, and at copies backed up as `.aar` archives, right before the Trash, and keeps them if they have changed.
- On Mac, after a crash, Oort NX no longer restarts cloud requests already marked cancelled or successful, including **Free up space**.
- On Mac, a cloud transfer waiting for storage cleanup starts on its own when cleanup ends.
- On Mac, if macOS refuses a Steam launch after you stop waiting, the next launch directly from Steam no longer credits the previous player's profile.
- On Mac, if Oort NX cannot prepare the cloud saves folder, the game no longer falls back to the previous folder. Oort NX keeps your cloud setting and tries it again the next time you press Play in Oort NX.
- On Mac, if macOS refuses to store the save setting, the game does not start and Oort NX offers to open the Saves settings.
- On Mac, after an interrupted removal, a restart of the computer no longer leaves the library unavailable with “Removal could not be fully undone”, and neither does a Trash that Oort NX is not allowed to open once the files are back in place.
- On Mac, removing a Switch game that has no app or build workspace to move changes only the library. It no longer creates a file recovery record. If the Trash cannot be opened at the start, removal stops before changing the library. If one file is blocked during recovery, Oort NX still restores the other files it can safely put back. **Retry recovery** resumes the existing recovery without removing the game again.
- On Mac, several German, Spanish, Italian, Brazilian Portuguese and Simplified Chinese labels and messages now distinguish selecting a game, removing it from the library, saving the library and keeping game saves. The Italian cloud import list uses the correct word for one or more additional games.
- On Mac, the console keeps long command names readable by placing the actions below the filters when needed. The background picker fits its preview beside the grid in a small window.
- On Mac, the console counts errors in your language. Choosing a filter or copying no longer shifts the other commands.
- On Mac, a build held by a save operation says what it is waiting for. The finished build stays beside the installed one.

## 0.6.3 — 2026-12-13

### Added

- On Mac, **Permissions** in Settings shows the status of notifications, your game folders, external drives, the Google Drive connection and the controller Home button. Depending on the row and its status, choose **Allow**, **Check** or **Open System Settings**. Under **Ask for everything missing**, **Ask** starts one request at a time. If a request times out, Oort NX stops the series. Oort NX does not request these permissions when it starts or when you open the page. Use **Check** on the Google Drive connection row. Depending on your keychain settings, macOS may ask for access to the connection password again.

### Changed

- Publishing an Oort NX version updates the downloads and release notes on the website. The published guides stay as they are until the guides are published separately.
- On Mac, new Switch builds start offline if the Nextendo profile is missing or damaged and you use Nextendo mode or automatic mode with a game built with Nextendo. The nxnative engine can create an SSL context offline. It remembers the window size for each game and labels keys according to your keyboard layout. On AZERTY, ⌘1 to ⌘4 and ⌘/ work without Shift.
- On Mac, the release uses the `app.oortnx.mac` identifier and keeps your library. Oort NX copies settings from the previous domain, except update choices, without changing that domain. Dev copies keep their identifiers. After copying from a non-empty domain, Oort NX says that macOS may ask again for notification or controller access. The notice stays pending until you choose **See permissions**, which opens Settings, or **Later**, which dismisses it.
- If a Mac copy of 0.6.1 or earlier finds 0.6.3, it downloads the update but refuses to install it because it does not recognise the new identifier. Download the DMG from [Releases](https://github.com/sofianbll/oort-nx/releases/latest). The release card and page on the website, and the French and English Atom feeds, show the manual update notice and link.
- On Mac, in new Switch builds, a missing controller bus no longer stops the game. Stadia controllers rumble, and certain Joy-Con setups no longer crash the game. The picture keeps a steady pace on slower screens. Switch 2 games that request it offer **TV resolution**, from 720p to 4K, under **Picture** in the game options. Installed game apps keep their engine until you build them again.
- On Mac, the update offer and **Update installed** show release notes in French when you use Oort NX in French, and in English otherwise. The dialog shows the short summary when there is one and aligns the text to the left. If the notes do not fit, use up and down to scroll. The dialog shows a hint if there is room. You will see this change when you update from 0.6.3 to a later version.
- On Windows and Linux, Oort NX uses the identifier `app.oortnx.desktop`. The new folder is `%LOCALAPPDATA%\app.oortnx.desktop` on Windows and `~/.local/share/app.oortnx.desktop` on Linux. On first start, Oort NX tries to copy your library, play time and settings from `io.github.sofianbll.oort-nx.desktop` without modifying that folder. If the copy fails and the previous folder is present, Oort NX uses it for that start. On Linux, a WebKit cache alone does not stop Oort NX from retrying the copy. On Windows, uninstalling with **Delete the application data** selected removes both folders.

### Fixed

- On Mac, if a message arrives while a dialog is open, Oort NX waits before showing it. The controller and keyboard keep working in the open dialog.
- On Mac, if Oort NX quit or crashed during a launch, you can choose **Play** again. At startup, Oort NX releases the launch locks of games that are not running.
- On Mac, when you remove a game, Oort NX takes you back to the screen where you opened its page, either Collection or Spotlight.
- On Mac, "Checking for updates…" and the update dialog's **Close** appear in your language.
- On Mac, if an update declares that it needs a newer macOS, Oort NX no longer offers it at startup. **Settings › About** shows the requirement after a check. **Check now** lists both macOS versions and offers **OK**. Nothing is downloaded, and your current version keeps working.
- On Mac, when Google Drive limits requests, Oort NX retries a few times and waits longer between attempts. If the limit persists, it tells you and records the Google code in the system log.
- On Mac, if Google Drive disconnects, a game whose app is in your cloud keeps **Download** dimmed. Press it to open Cloud library and reconnect. If you are offline, the game's page tells you when to refresh. For a game imported from the cloud but not yet listed, Oort NX offers **Refresh** instead of "Game files not found". When **Download** cannot start, the page gives the reason: an open game, saves in use, a library refresh, an app update, a build using these files, the game icon or storage cleanup.
- On Mac, if Google Drive returns an unknown error, Oort NX asks you to try again and offers **Open log** instead of "Check rclone". For another provider, choose **Change connection**. If the Google Drive tool has moved, **Download** tells you so and opens Cloud library.
- On Mac, the **Cloud library** page in Settings says what to wait for if a build, update or transfer keeps its buttons dim. **Reconnect** from a message opens that page. Oort NX reports an expired sign-in instead of "Connection status unavailable". A game's cloud panel shows **Not checked yet** with **Refresh** when Oort NX has not checked a copy. For files that differ from the cloud, it shows how to send them again with **Show in Finder**.
- On Mac, if you choose a different engine folder, Settings marks the path **not saved**. **Reveal** and **Re-check** stay dim. If you press either, Oort NX says **Save first.** **Library refresh** does the same if you choose a different Game apps folder.
- On Mac, in a game's settings, **Open log** stays dim until a build writes a log. The button explains when you will have a log instead of opening an empty console. When the game's app is missing, **Picture** says the settings apply once you build the game again. Under **Mac app** in **All settings**, Oort NX explains that **Rebuild** first looks for the missing game files in your cloud. It also says how to cancel the search, as the short panel does.
- On Mac, when Oort NX cannot tell whether the last start of a game finished, Play says so and offers **Try again**, instead of doing nothing.
- On Mac, the **Play** button of a Switch game reads **Starting…**, dimmed, from the press until the launch screen.
- On Mac, the notice about the controller's Home button gives the path in System Settings and says that a mouse or a keyboard is needed there. Its button reads **Open System Settings**, or only **OK** when Oort NX cannot open them.
- On Mac, a save recovery that failed says so at Play, with **Try again**, **Open copies** and **Open log**, instead of asking you to wait again.
- On Mac, if cloud saves cannot be set at launch, the game uses the save on this Mac. Oort NX shows the reason and **Open Saves settings** after the launch screen closes and after you answer any open notice. If nothing launched, Oort NX no longer says the game is starting.
- On Mac, a save that cannot be copied for lack of space says so in your language and offers **Open Storage**. Other copy failures quote macOS.
- On Mac, an update that is installed but did not reopen by itself now reads **Update installed**, with **Quit Oort NX** and **Later**, instead of "Update unavailable" with a **Retry** that installed it again.
- On Mac, update errors appear in your language if Oort NX cannot reach GitHub, GitHub returns an error, a download does not finish, or the app cannot update itself or replace its installed copy. The Xcode and engine lines in the update dialog are translated too.
- On Mac, if Oort NX 0.3.0 or earlier left data on your Mac, Oort NX names the version and folder and offers **Show in Finder**.

## 0.6.2 — 2026-12-07

### Changed

- On Mac, updates will keep working after Oort NX moves to `oortnx/oortnx-app` on GitHub and the app takes the identifier `app.oortnx.mac`. Any other repository or identifier is still refused. Nothing changes on screen.

### Fixed

- On Mac, a build that Oort NX refuses to start now says why and offers the button that fixes it, instead of "The build environment is incomplete" with only **Open log**: **Import prod.keys** for the keys, **Open Setup** for Xcode, Metal and Python, **Open Storage** for disk space, **Open Game folders** for the Game apps folder, **Open Engine settings** for the engine. When another task is running, the build waits its turn. If you press Play before the first check of this Mac has finished, the build is queued and the check starts.
- On Mac, a failed build says what to do on the game's page, and the second button fixes the cause when it can (keys, space, engine). **Open log** opens the log of the last attempt inside the app, not an old one in Finder. A queued build that is refused leaves its reason on the game's page. **Rebuild** during another build closes the panel and shows the game as queued. The "No profile" and "profile differs" failures no longer quote addresses or `header_key`, and offer **Open Engine settings**.
- On Mac, one press no longer stops a running build. Quitting, closing the window and **Cancel build** (in Add Game and in Activity) ask first, with **Stay** or **Continue** preselected. The question closes by itself if the build ends in the meantime.
- On Mac, you can add a game while another one builds: **Add a game** opens a new draft, **Add and port** joins the queue and the library marks the game **Queued**. The running build stays reachable from Activity and from its own tile. When something blocks a build, Add Game names it, with **Open Setup** or **Open Storage**.
- On Mac, instructions now point to places that exist: the engine and folder messages name **Settings → Switch** in every language, and a game with missing files tells you to choose **Attach sources…** first.
- On Mac, removing a game says what goes to the Trash, including the build cache, and the button reads **Remove** when nothing on this Mac is deleted. **Delete game files and build cache** says the files go to the Trash and that emptying it frees the space. Its confirmation lists what goes, and what stays (a folder, or a file another game uses) with the reason.
- On Mac, a game you never built offers **Build** instead of **Rebuild**, and **Show in Finder** says that it shows the game files. The default **Game screen** setting says that it also applies to games already in your library.
- On Mac, the engine settings, the Setup check and the cloud save messages are translated, and the checks read **OK**, **CHECK** and **BLOCKED** instead of PASS, WARN and BLOCK.

## 0.6.1 — 2026-12-05

### Changed

- On Mac, new Switch builds use the updated nxnative engine. Nextendo no longer holds up a build or a launch, and the rideable boats of Mario Kart World work in Free Roam. Installed game apps keep their current engine until you compile them again.

### Fixed

- On Mac, a Switch game whose app was removed, after a disk cleanup for example, no longer shows **Unavailable** while its game files are still on this Mac. The main button reads **Build** and the line under it says **App not found · Game files on this Mac**. When the app is in your cloud library, the button reads **Download app**. When nothing can make the game playable, the button reads **Attach sources…** and the line says what is missing.
- On Mac, a failed or cancelled build stays visible with **Try again** and the log, in Collection too. While the Metal check blocks builds, **Build** opens **Settings → Engine** from Spotlight, Details and Collection, and A on a Collection cover does what the game's main button does. In a game's **All settings**, a row that cannot run, such as **Play** without an app, is dimmed and says why.
- On Mac, a game set to Online or Automatic starts offline when Nextendo does not answer within about 4 seconds: no network, a silent server, an expired or signed-out account, or a sign-in in use by another game. A game built with an older engine also starts offline instead of asking for a rebuild. Activity gets one line saying so, and no dialog stops Play.
- On Mac, a build no longer fails when Nextendo cannot be reached. It goes on without online play and says so in one line of its progress, and the game plays offline and on the local network. When the engine ends a Nextendo stage with a warning, you see a short warning instead of the engine's error.
- On Mac, when the Switch keys are missing or refused and the engine folder is found, the nxnative detail in Integrations reads **Open key settings** and selects the prod.keys row. The file picker opens only when you press that row.
- On Mac, when the engine is missing or new builds are blocked, the nxnative detail reads **Open Setup** and opens the Setup check, where the engine can be downloaded.
- On Mac, every card of the Setup check that needs something now has a button. An engine folder Oort NX cannot update offers **Show folder**. A Metal compiler without a tested download offers **Allow untested builds**, the same choice as in the engine settings. When git or make is missing, the card points to Xcode, which installs them, instead of asking you to reinstall Oort NX. A failed download says why, for example no connection, and A tries again. The A hint only shows when A does something.
- On Mac, the Keys row of the first launch shows when your keys are imported, or why a file was refused, and **Continue without waiting** goes to the next page instead of closing the tour. **Settings → Switch → Keys** gives the same reason, and says the keys are optional when the engine reads extracted folders.
- On Mac, when the engine's version is not the tested one, the engine settings and Add Game point to the update in Setup instead of the untested toolchain override. When the newest nxnative needs a newer Oort NX, its row offers **Check for Updates…**.
- On Windows and Linux, a game that wants files copied into its folder is checked on the disk: once the files are there, **Play** works. Until then its page offers **Open folder** and **Open the project**, and says what to copy where.
- On Windows and Linux, a program that moved shows **Choose the program**. The game you choose again keeps its play time and favorite. **Settings › Home** lists your programs.
- On Windows and Linux, a game folder on an unplugged drive is named by a card on the home screen, with **Refresh library**, instead of the games disappearing without a word.
- On Windows and Linux, a game whose recomplauncher.json cannot be read offers **Open folder**, and **Choose files** leads to the file still missing.
- On Windows and Linux, errors are sentences with a way out. A failed start shows **Try again**, **Logs** and **Quit**. A second Oort NX on the same library says so. A program asking to run as administrator, a game getting ready and a setup step that left a file out are named. Cancelling a setup step is no longer reported as a failure, and a game's own exit message is quoted as the game's.

## 0.6.0 — 2026-11-30

### Added

- On Windows and Linux, Integrations in Settings follows the same steps as on Mac. Open a row to see how to link and verify a source, engine or service.

### Changed

- On Mac, new Switch builds use the updated nxnative engine, with changes to shader compilation and Joy-Con reconnection. Installed game apps keep their current engine until you compile them again.

### Fixed

- **Import games from the cloud** counts the games added and names the ones to add from files on this Mac. Switch packages can still be imported when a Switch 2 NUP is in the same folder.

## 0.6.0-alpha.1 — 2026-11-29

- **One desktop version:** Oort NX is available on Mac, Windows x64 and ARM64, and Linux x64. This is a pre-release.
- **Switch on Mac:** this alpha keeps the same nxnative engine as the previous Mac beta. Installed game apps are unchanged.
- **Windows and Linux** now share the root Swift package and source tree with Mac. The source move keeps the PC library, settings and profiles in their existing locations.
- **Windows and Linux:** Steam and online-information rows use the same decisions in first steps, Add game, Activity and Settings. A second press on the same outdated row does not repeat its action.
- **My profile** keeps each total on one line at larger interface sizes and in every language, and shows achievement texts in full. An empty card says what to do and offers no **See all**. The buttons at the top are selected like **See all**, and the week writes the time above each day played. With a controller, ZL/ZR go to the first and last item, Right reaches Friends, and the hints show that holding Menu opens **Profile page**.
- **Settings → Switch → Keys** no longer shows the private file’s location. Checking the keys does not change file permissions.
- **Settings → Account → Nextendo** wraps access and verification messages across the account row instead of squeezing them next to the buttons.
- **Play on Mac** opens the selected app rather than another copy with the same identifier. Rejoining a Switch app opened outside Oort no longer creates a play session, including when it opens at the same time as Play.
- **Cloud library** keeps reading rclone’s output when macOS is slow to close its streams, instead of reporting a successful command as unavailable.
- **Cloud library** keeps its single rclone when the Mac is busy: a daemon slow to start is no longer stopped for a 30-second fallback to one rclone per command, and its private folder can no longer be removed while it is being created.
- **Cloud library** stops an oversized rclone download. It checks the archive before unpacking it and verifies the executable before installing it.
- **Library refresh** can stop waiting for a source scan without cancelling a separate scan that is still needed. A Steam scan that finishes after the watcher stops no longer restarts it.

## 0.5.0-beta.4

### Added

- **⌘K** opens a search over everything: start a game or open its options, go to a setting, run an action. It shows recent and suggested choices before you type, forgives accents and small typing mistakes, and works offline. With a controller, press Y in **Find a game**.
- Each kind of controller has its own drawing: Xbox, PlayStation, Switch Pro, Joy-Con pair and single Joy-Con. Controls links every button to what it does, in the library and in a game, for the connected controller or another one.
- **Undo**: removing a favorite, hiding a game, removing a Mac app tile, restoring a game's default settings or clearing searches shows a notice with Undo. ⌘Z does the same; Activity keeps the last one. Hold X, or press Tab, to choose the notice or a tip without losing your place; it stays 15 seconds, and as long as it is chosen.
- Search shows your four last searches, kept on this Mac per profile, and a row that clears them.
- X on a changed row in Settings puts back that row alone, with Undo. The group still asks first.
- **Copy settings to another game**, in a game's All settings → General: choose the game, see what changes, copy, undo.
- Two tips, shown once when they would help. **Tips**, in Settings → Controllers, turns them off.
- Three more sound packs made by the app, in Settings → Sound: **Frost** (lively and crisp), **Mist** (wide and soft) and **Nucleus** (low and clean). They play the notes of the Oort voices, follow **Compose** and are set to the measured loudness of **Oort**. The default does not change.
- **Sound pack** now steps through **Oort**, **Frost**, **Mist**, **Nucleus** and **Other**. Selene, Pollen, Umbra, Impulsion and imported packs are chosen on the **Other pack** row shown under Other. Nothing is removed, and a pack already chosen stays chosen.

### Changed

- **Library refresh** now checks the game apps, the enabled sources and the cloud together, from the + card, ⌘K and Settings, and says what changed or what could not be read. In Settings it replaces Scan game apps. Pressing it again starts over.
- The cloud library is read from one rclone, many folders at a time, and records already read are kept: a refresh takes seconds instead of minutes.
- **Settings → Multiplayer → Nextendo players** lets you choose where to show the count: on covers, on the selected game, in Details or on the game page. Turn off all four to stop the requests.
- **Disconnect** (Cloud library) says what is erased and can keep the Google ID and secret: reconnecting does not ask for them again.
- Removing a Mac app tile no longer asks first: Undo puts it back.
- Error messages read on their own say what to do, and empty screens say what fills them. An error that is in the log offers **Open log**.
- The control center opens with **⇧⌘K**; ⌘K is now the search.
- In French, making a game’s app is always “compiler”.
- A game started from Oort asks to quit in your language, and unsaved progress has one sentence everywhere.
- What goes to the Trash says Delete; Remove only takes something off a list.
- + says Options everywhere in Spotlight and the Collection.
- The ring that fills while a button is held also says Search and Control center.
- Opening a web page with a controller asks first and shows the address.
- Every choice has ‹ › to click in game options and Add game, and says ← →.
- The pointer hides when a controller is picked up, until it moves.
- The profile's on-screen keyboard is one shared piece with symbols and accents. It opens in every text field a controller reaches: game search, settings, mods, pictures, keys, friend code.
- Reset group asks first in Settings, on Cancel, and says when the change is immediate.
- A right click on a game or a card opens its options, like +.
- Quit and Restart ask first in the control center, on Cancel.
- Prompts name what was used last: a controller's buttons after a press, the Mac keys after a key, a click or a real move of the mouse. A small nudge changes nothing.
- The control center keeps five icons with Power in the middle. Players joins the Profile card.
- French addresses the player with « tu » everywhere, as the site, Windows and the phones do.
- Google Drive settings show what is in your cloud and what stays on this Mac, even before you connect. Setup suggests separate game and ROM libraries, explains when a folder does not fit, and asks before creating anything. **See my games** turns on the library and opens the Cloud tab.

### Fixed

- Mac dialogs keep Cancel on the left of a destructive pair and stack four or more answers. Unsaved settings open on Save; Escape keeps the draft.
- After looking at ROM folders, cloud setup resumes an interrupted check of the old games folder, so Continue is available again when the check finishes.
- Cancelling **Library refresh** discards late local scan results and does not start a new Drive import when the scan ends.
- A library copied from the folder of Oort NX 0.3.0 now names its own folder: games, settings and queues no longer point at the old one. A library copied earlier is repaired once, after keeping its files; the old folder is not changed.
- On Mac, the two About credits headings stay readable on light palettes.
- An interrupted removal or a waiting build from the previous library stays with that version, even on an external drive. Builds already waiting in the new library still install there.
- An explicitly selected rclone link keeps working when its package manager upgrades the executable.
- ⌘K leaves Settings dialogs in charge. Refreshing the games keeps the same palette row selected, or clears the selection if that row is gone.
- Mac pre-releases check a wider release list so newer releases for other systems do not hide Mac updates.
- In the control center, B says Back inside a card, and ⌘K closes what it opened.
- A library that only has the older `library.json` still opens with paths to its copied files. The older file stays untouched.
- ⌘F, and holding − in the Arcane layout, search from a game’s page too.
- With button hints off, the mouse keeps Back on screens that have no other way out.
- Every choice of a file, folder, app or picture opens Oort’s own picker, and sound packs ask in Oort’s dialogs: a controller reaches them all.
- With several controllers, the one last pressed drives the menus and names the buttons.
- A view that redraws or scrolls under a still pointer no longer takes the focus.
- An update offered at launch opens on Later.
- B on the first page of the setup assistant no longer skips it all; Skip setup stays a button.
- The rows of games and the screenshots follow two fingers; the wheel moves the Collection.
- Screenshots: Previous and Next take a click.
- A click puts a moved tile down; its hints take a click too.
- Every hint of the Spotlight page and the Collection takes a click: card options, Details, Options.
- The launch screen can be left with B or Esc after four seconds; when Oort is not active, its click-to-close button stays visible even with button hints off. Keys no longer act on the screen under it.
- Cancelling a restart from the command palette leaves no restart pending.
- The on-screen keyboard follows the device in use without leaving the field. Physical keys still navigate and run palette results, and VoiceOver names the selected result and its action.
- A second HID controller can take over when its fallback delay expires. Back in a launcher window, the next controller input hides the pointer again.
- Held Return and Space cannot confirm twice; held arrows still move the selection.

## 0.5.0-beta.3 — 2026-11-25

### Added

- The controller is drawn in dots and lights up what you press, in Settings → Controllers, Controls and Players.
- The stick dead zone uses the shared slider.

### Changed

- Every colour, space, radius, stroke and motion in the screens comes from one token source; search fields, tabs, tags, progress bars, panels, wells and focus rings are shared pieces.
- Labels are written as sentences instead of capitals, in the seven languages.
- The focus ring of a picture has a dark edge, and text over a game's art is darker behind, so both read on any picture.
- The 27 palettes keep text at 4.5:1 and shapes at 3:1; Catppuccin Latte, Rosé Pine and Miasma are adjusted as they load.
- Increase Contrast and Reduce Transparency in macOS are followed.

### Fixed

- An exFAT or FAT32 drive was read as full, which refused mods and saves.
- The Add game steps were in English in other languages.

## 0.5.0-beta.2 — 2026-11-25

### Added

- **Compose** can give Games, the platform ribbon, Players and Lists their own sequence. A place without one follows Everywhere.
- ZL and ZR reach the top and the end in game options, Details, search, mods, cheats, saves, themes, file picker and lists.
- A sinks the focused button, row or tile, as a click does.

### Changed

- One focus ring glides from game to game on the home screen.
- Setup cards, Details links and dialogs use the shared surface; the Sun no longer shows through the Add profile button.

### Fixed

- Setup rows without a description are centered.

## 0.5.0-beta.1 — 2026-11-25

First public release from Oort NX's own repository. It also carries everything prepared for 0.4.0, which was not published.

### Added

- The Oort cloud as the default living background, drawn by the graphics card, with new colors. The earlier colors stay under **Oort Vesper**.
- Keys, switches, sliders, rows, panels, tabs and dialogs share one surface, one press and one halftone.
- The Oort, Pollen, Umbra and Impulsion voices are made by the app. Notes climb as the focus moves; **Compose**, in Settings → Sound, chooses the sequence and octave or lets you pull eight notes of your own. Selene's sounds stay available.
- Oort NX has its own identity (`io.github.sofianbll.oortnx`) and folders. The first launch copies an existing library, checks every file and leaves the original unchanged. Sign in to connected services again and grant macOS permissions once. Versions up to 0.3.0 do not update to this one by themselves: install the DMG once.
- Controllers: a held direction repeats, the right stick scrolls quickly, L3 searches, and ZL/ZR reach the first and last setting.
- Settings start with one search field; **Changed settings** has its own row.
- Updates understand alpha, beta and release candidate versions. A beta finds the next beta.
- A styled installer image.

- Settings open like System Settings: a sidebar of subjects, grouped rows and one help line. Search finds rows by their current and earlier names.
- Each game has a full settings page, sorted from what its build offers. A short panel beside the game holds the few useful rows; **All settings** opens the page.
- Spotlight and Collection keep four tabs: All games, Installed, Cloud and Favorites. The others stay one setting away. Sort and filter open in a side panel, and an active filter shows beside the tabs.
- Controller layouts: a short press of Home opens the control center, a long press the full menu, + the options of the selected item and Y the search. The earlier Arcane layout stays available. When macOS keeps the Home button, Oort NX says so once.
- Platform cards open as a vertical ribbon with the platform logo alone, press to lock and B to leave.
- A Players screen assigns up to eight places. Order, names and modes reach the game only when its build supports them.
- Interface size from 80 to 125 %, in Settings or with Command-plus, Command-minus and Command-0.
- Change metadata shows sources and the reading pane side by side.
- Browse your files inside Oort NX. The format words (NSP, XCI, NSZ, XCZ, NUP, keys) are explained where they are asked for.
- The Dock icon shows the progress of a long operation.
- A skippable first-run tour for language, controllers, profile, local games, services and appearance. Previously configured libraries see only the highlights.

- Filter Spotlight by platform from the first tile. Press up or down to browse and close to keep the choice for this profile.
- Import Switch games from game files alone in your own cloud library or a followed reference. Personalize them before downloading, and find them with the **Cloud** filter in Spotlight and Collection.
- Cloud downloads trace the rising fill on Spotlight and Collection covers with a band of light that glides between progress updates and briefly forms the Oort mark on success.
- Pause an app or game-files download from Cloud library or Activity. The paused download stays first after a restart and waits for Resume.
- The Cloud filter in Collection explains how to connect, when it is looking for games, and whether the check failed or there is nothing to download. Setup points to the filter after activation.
- Following a Drive reference explains what readers can download, does not share your library in return, and makes lost access explicit.
- Free up space shows the total selected for the local Trash and explains that the verified cloud copy and saves are unchanged.
- Switch Details explains the next action and where the app or game files are. A transfer that cannot be started is shown as a status, with no duplicate byte count.
- Update an unchanged app from a verified newer copy in your personal cloud. Oort NX asks first and keeps the previous app.
- Switch game Details shows the installed app’s engine date and update status. An update icon appears on the cover only when the app is older and its game files are available.
- The home bar and **Integrations** page show each service’s status and open its settings without activating it.
- Add local Mac apps as library shortcuts without changing the apps or recording play sessions.
- **Sound & music** offers built-in and local sound packs, with Selene among them.
- Drive reuses an existing rclone or asks before downloading it from upstream. The app no longer embeds rclone, and you can trash Oort NX’s own copy without removing your connection or files.
- Before writing to an existing library, the update warns about returning to 0.3.0 and keeps a verified copy of launcher data. It keeps essential files first and names omissions. If copying fails, you can retry or open the app without a copy for this launch. Games and saves are not copied.

### Fixed

- A Switch game's background is shown again on the home screen.
- Setup explains when a build lacks bundled Python and tools, and localizes the Python startup diagnosis. Install all no longer changes an existing engine checkout; the engine card asks for confirmation and names the folder.
- Platform labels show the monochrome platform mark and name, with a distinct Switch 2 mark and generic fallbacks.
- Cloud operations check the selected Drive account and folder IDs. Changing either no longer reuses an approved transfer or a separately chosen game-files folder without confirmation.
- Game-file downloads keep their selected provider. An incomplete cloud check keeps previous results without marking them verified.
- Review and save a single Settings draft for launcher preferences, including multiplayer, cloud saves and the toolchain override. Appearance, sound and language preview without saving. Connections, library moves and engine updates keep their own confirmations.
- Reopen the launcher safely after choosing the newest engine.
- A Drive outage preserves the last known availability of cloud games across launcher restarts without treating it as verified synchronization.
- A confirmed cloud library move can resume after interruption. It verifies both folders and refuses new archives outside the plan or conflicting copies.
- Cloud setup recognizes `Switch/Games` inside the chosen library without changing a saved game-files folder.
- Recent sessions and archived playtime are saved together so a session cannot disappear as it leaves the recent list.
- Switch Play keeps the original profile and observer after installation, VPN confirmation or icon signing; it does not start the old app after a failed replacement.

## 0.3.1

### Fixed

- **Who's playing?** keeps the selected portrait's glow visible, including at both ends of a scrolling profile list.

## 0.3.0

Based on Arcane 0.2.1. This is the first release in the fork's own `MAJOR.MINOR.PATCH` series.

### Added

- Choose a global display in **Settings → New games** and override it in **Game Options → Next launch**. Only compatible game builds use the setting. A disconnected display falls back to the launcher's display; `env.txt` takes precedence.
- **Cloud library** on a ported game's Details page, opt-in through a private rclone remote: verify app and build-cache backups, free a verified local copy via the Trash, or download a missing copy.
- Navigate Arcane with a PowerA **Lic Pro Controller** through HID when macOS does not list it in GameController. Automatic prompts use Nintendo button names; in-game input is unchanged.
- **Nextendo sign-in** in **Settings → General → Online services** when the selected nxnative checkout supports it. Compatible game apps expose their own **Network** choice in **Game Options → More settings**. Offline and local play do not require an account.
- **Nextendo-enabled game builds** when the selected engine supports `--nextendo` and a public client ID is configured. Building does not require signing in; if the engine cannot prepare Nextendo, Arcane shows the error instead of retrying offline.
- Manage **Nextendo friends** in Online services: add by friend code, accept or decline requests, remove friends and find recent players.

### Changed

- The fork displays **Oort NX**. The halftone and particles icons carry over from the previous release; **Oort** is the default palette when no choice is saved. Installed `Arcane.app` copies keep their path and update in place.
- In games rebuilt with the new engine, holding controller **+** no longer opens the overlay by default. Set `DM_OVERLAY_MENU_HOLD=1` in the game's `env.txt` to restore the gesture.
- **Cloud library** puts the last real connection check and its recovery action first, opens both folder choices in one assistant, and uses the same Selene badges and progress across the library and Activity center. Cloud-only apps offer **Download**; R3 changes the sort in both Spotlight and Collection.
- **Rebuild** checks the original sources and verifies any cloud-backed cache before preparing the workspace. Download the cache or explicitly confirm rebuilding without it.
- **Game Options → Mods** separates file mods from code mods, with separate ordering and notes on when each takes effect.
- Simplified Chinese copy for the fork's additions is a first draft awaiting review by a native speaker.

### Fixed

- With Cloud library turned on, Spotlight and Details keep the existing Cloud library link when the round button is hidden.
- After a connection interruption, the Activity center and the game's Cloud panel keep the reason and the **Resume** action after the alert closes.
- Running out of local disk space during a cloud transfer names the affected volume without pausing the queue as if it were offline.
- Replacing a different installed app from the reference library asks for confirmation and shows where the previous app was kept. An unreachable reference no longer blocks a verified personal copy.
- **Next launch** in Game Options follows the app language, and the Cloud panel no longer repeats an error already shown in its status.
- The control center's **Profile**, **Library** and **Power** submenus: their buttons all take the width of the widest, the pointer reaches them above the icon, a click on another icon opens its submenu in place of the open one, and the page behind blurs under a heavier veil.
- Automatic **Remote play via ZeroTier** can select a single ZeroTier adapter for LDN or LAN even when Tailscale is also connected. Explicit game and environment choices still take precedence.
- Opening **Game Options** right after launch no longer crashes while checking cheat support in a custom engine checkout.
- A PowerA **Lic Pro Controller** using the HID fallback can still navigate Arcane after a game leaves it in Nintendo full report mode. No controller reconnect is needed.

## 0.2.1 — 2026-11-20

See the [validation checklist](docs/working-on-it/validation.md) for the state of manual checks.

### Added

- Arcane is available in **Simplified Chinese (简体中文)**. **Automatic** chooses it when the Mac prefers Simplified Chinese; a Mac set to Traditional Chinese keeps following its next preferred language. Steam descriptions and achievements are requested in Simplified Chinese. The Nintendo Store has no Chinese descriptions, so those stay in English with the usual notice. The translation is a first draft awaiting review by a native speaker.
- When a store has no description in your language, **About this game** shows the game's Wikipedia introduction in that language, credited with a link to the article. Simplified Chinese gets descriptions for Switch games this way, and Steam games without a text in your language too. Nothing is machine-translated, and a description you chose is always kept.

### Changed

- Arcane now requires **macOS 26 or later**. On an older Mac the current copy keeps working; when it offers this update, the download stops with "needs macOS 26 or later" and nothing is changed.
- If macOS runs Arcane as a temporary copy, because it was opened where it was downloaded, Arcane says so at launch: that copy can never update itself. **Open Applications** opens the folder to move it to.
- Updates keep working if the project's GitHub repository is later renamed to **Arcane**: this version also accepts releases served under `Bium23/Arcane`.
- **Updated nxnative to `99224562`.** Upstream adds or reports as playable on the Mac Resident Evil, The Witcher 3, L.A. Noire, LEGO Star Wars: The Skywalker Saga, Persona 5 Strikers and Tactica, Bloodstained games and more, and refreshes the shader maps of Pokémon Legends: Arceus, Pikmin 4, Ocarina of Time, Sonic Frontiers and FINAL FANTASY XII. It also improves audio pacing, controller layouts and stick diagonals. The required Metal compiler is still `32023.922`; rebuild a game to use the new engine. If you chose **Newest engine** at an nxnative commit this one includes, that choice ends and Setup offers **Update** to the tested engine. [Upgrade note](docs/history/engine-upgrades/2026-11-20-461a5f9f-99224562-review.md)

### Fixed

- Changing the app language now brings every Switch game's description in the new language, not only the selected game's, and a game not read yet in that language shows its last description with the language notice instead of an empty page. This also happens at launch when the Mac's language changed while Arcane was closed. If the connection or the provider fails, Arcane stops after a few attempts and tries again when you are back online. Steam pages opened offline in a new language keep their text, with the notice. **Clear** for the metadata cache also clears the Wikipedia texts.
- A porting that stops because the engine's game profile expects other shaders than the game files hold now says so, instead of "The porting stopped". It names both possible causes, game files of another version or a profile the engine has not updated yet, and what to do.
- Opening **Game options** could close Arcane: the Cheats row asked git about the engine while the screen was being drawn. Arcane now asks off the main thread and shows the Cheats state once the answer is in.
- The **Internal resolution** note in Game options no longer says native 1440p/4K is missing from the engine. It appears only for a build without a 3D render scale and now says so.
- On **Ready to play**, Esc and B now leave Add Game for the screen you came from. After a Rebuild they did nothing, and after a new porting they went back to its options. A failed Rebuild closes the same way; a failed new porting still returns to its options.
- **Open project docs** in About opens the online guide on every Mac. It used to look for a source folder that only exists on the developer's Mac and showed "Docs unavailable".

## 0.2.0 — 2026-11-18

See the [validation checklist](docs/working-on-it/validation.md) for the state of manual checks.

### Added

- Add installed Steam games for Mac to the shared Spotlight and Collection catalog alongside nxnative games. Arcane watches Steam install manifests to reflect downloads and installed games, and shows playtime and achievements when available.
- Steam game pages show **More like this** below About and Details, with related Steam games first and a fallback to matching Switch titles in your library.
- Steam achievements have a controller-friendly view with filters, sorting, public rarity, crystal tiers and an animated Arcane for unlocking every achievement.
- Shared game details show critic scores from Wikidata and optional IGDB. The metadata picker offers field-by-field suggestions from IGDB, LaunchBox and TheGamesDB.
- **Settings → About → Support Arcane** opens the project's optional Buy Me a Coffee page in your browser.

### Changed

- **Updated nxnative to `461a5f9f`.** The upstream update includes shader and texture fixes, audio output-route fixes, more game profiles and improvements in package discovery and pipeline preparation. The required Metal compiler is still `32023.922`. The new engine applies to games built with this pin.

- **New app icon.** Arcane's icon is now a crystal inside a glass sphere, framed by navy and plum ink strokes on light paper. The Light, Dark and Mono choices in **App icon** follow it.
- The shell keeps the same background renderer when opening Settings and returning home, preserving its frame and motion clock.
- Changing the theme updates the shared background and its shades even when the wallpaper and selected card stay the same.

- **Arcane** keeps the original blue moonlight as the default. Optional **Arcane Crystal** and **Arcane Flow** draw fine light threads bending in slow travelling waves, with faint ambient light and no broad beams or glass planes. Pink and cyan stay local, with very small colour changes over three minutes. Both are rendered live, with soft particles and the shared motion controls; no pictures or video. The existing theme identity and preferences stay compatible.

- The app opens on the moving backdrop and brings the first Spotlight library in with growing tiles and a gradual game background. The welcome and Setup share that backdrop during the entrance; fullscreen waits for the window to be drawn. **Entrance animation** replaces the old Intro animation label while keeping its saved value and boot sound. The separate intro and preparation message are removed. The entrance always plays to its end: keys, clicks, the wheel and the controller wait for it, and the top bar and button hints come in last.
- Native alerts and file pickers take priority over controller actions as well as the keyboard and menu commands, so actions do not reach the library or an Arcane dialog underneath.
- The remembered **Game files** folder is kept for the picker without scanning it at launch. Choosing a folder or files in Add game starts the source scan; library refresh continues to discover installed apps.
- The app is now called **Arcane** in every visible place: window, menus, Settings, About and texts in all six languages. Your library, settings and data stay where they are. The development copy is Arcane Dev.
- Settings are grouped into **General**, **Library**, **Porting** and **System**. Launch screen, Surprise me, session card and hidden games are in Library → Games; keys, cloud saves and build caches have their own Porting pages; Rumble sits with the other new-game defaults; Console is in System. Every setting keeps its value.
- Players coming from NX Library see **Welcome to Arcane** once: the new name, what's new, and an offer to add Steam games for Mac when Steam is found and still off.
- A first launch starts from what is already on the Mac: installed Steam games for Mac and games you already ported, each with a count. Choose whether Steam joins the library, then open it; **Porting** leads to the setup for converting Switch games. Nothing changes on disk until you open the library.
- After an update, the app file becomes **Arcane.app** the next time you quit, in the same folder; the Dock keeps opening it. It stays as it is when the folder is read-only or an Arcane.app is already there.

### Fixed

- Steam receives Play once Arcane submits the launch cover, so a fast Space change can stay behind the waiting screen.
- The waiting screen stays up when a cold Steam launch pauses during its startup interstitials.
- Steam can finish opening windows behind the waiting screen without Arcane repeatedly hiding them and switching macOS Spaces.
- The waiting screen leaves the bottom-right corner free of app branding.
- Spotlight loads installed mods and the lower game page when the page opens. Moving on the game row skips the Details calculations. Spotlight and Collection save the last selected game in the background.
- Open library remains available during the initial scan, so an unresponsive folder cannot hold up first launch. Leaving cancels the request; sources can be added later in Settings.

- Updating the app preserves existing copies beside it, including files named `(new)` or `(old)`. Each update uses its own staging directory; a failed Trash operation keeps the previous app.
- If an older copy changes the legacy library after migration, **Keep Arcane’s library** preserves the current games and sources and archives both versions before continuing. The libraries are not merged.

- Spotlight reuses decoded game artwork on its first frame after returning from Settings, preserving personal picks and Steam icons. The Mods card keeps its prepared cover across navigation instead of briefly returning to its empty background.
- Porting shows **Preparing the first launch** during the engine's prewarm phase instead of estimating it from an older build's finishing time. A prewarm warning explains that missing pipelines are prepared when the game first starts.
- NUP discovery keeps a selected program separate from its application and DLC identities. Rebuilds explicitly select that program when the engine supports it; older NUP records keep program zero.
- Local save backups include additional users and their registry. Restoring an older backup preserves other local users; interrupted replacements and interrupted recovery retain verified backups and unexpected external changes. Cloud sync remains limited to the primary user and device save.

- First launch keeps the Steam switch choice after quitting during Porting and uses the saved Steam folder for discovery and activation. An incomplete Steam read offers **Retry** instead of saying no games were found.
- Notification permission is requested when a porting starts, rather than when opening the library.
- Scrolling a game page can keep focus on its achievements card; Game Details is disabled while another panel owns input.
- Achievement requests made before Steam is configured are retried when its source becomes available.
- The achievements list keeps following the selected row after quickly closing and reopening the screen. Validated in Dev by the maintainer on 16 November.
- Automatic logo searches use the game's Switch or Switch 2 platform.
- Steam libraries that return after a scan join file watching on the next scan, even when their paths have not changed. Event paths under `/var` and `/tmp` are recognized consistently.
- Steam achievement and playtime readers reject unsafe or changing files through the shared bounded reader.

## 0.1.4.3 — 2026-11-12

### Added

- **Six interface languages and independent region preferences.** English, Italian, French, German, Spanish and Brazilian Portuguese, selected from the Mac automatically or in **Settings → Start-up → Language & region**. Dates, numbers and sizes use the selected region. Language is selected directly from a list; Regional formats explains its scope and previews dates, numbers and sizes. Game language stays separate. Known catalog genres translate locally without changing saved metadata. Supported Nlib descriptions are requested in the interface language, with cached descriptions reused across regions sharing a language and an explicitly labelled fallback when unavailable. Language changes preserve the visible page and reuse fresh metadata instead of repeating English searches; Switch 2 IDs are included in localized lookups. Translation resources and placeholders are checked in packaged apps.
- **Storage by game.** Settings → Storage lists each game's app, build cache and logs, with the largest caches first, including hidden games. **Delete cache** removes only that game's build cache after confirmation, preserving the app, original game files, saves and logs. A shared cache is explained before deletion; unavailable folders are labelled rather than shown as empty. Cleanup runs without blocking the interface and waits until builds finish. File sizes include hidden files, shared paths count once in totals, and free space refers to the selected Game apps volume.

### Fixed

- **Adding NSP, XCI, NSZ and XCZ files works with the newest engine.** With **Newest engine** at a recent nxnative, every package add stopped with an error about `configure_dotnet`, a function the engine removed. NX Library now reads packages with old and new engines alike.
- **Cancelling or quitting during a build stops the engine's tools.** The engine now runs each tool in its own session. NX Library gives it time to stop them, then stops anything left, so quitting mid-build no longer leaves a shader build or `xcodebuild` running in the background.
- **Saves are not replaced while a cloud download is unfinished.** If the engine's download of a cloud save was cut short, the next game start puts this Mac's save back. Import and restore wait for that start and say so.

### Changed

- **Updated nxnative to `8a5c5e7e`.** Building no longer needs .NET, so Setup has no .NET card and its downloader is gone. Upstream reports fixes for rendering, shaders, textures and memory across many games, including Ocarina of Time terrain and Star Fox scene changes, steadier movies and ProMotion full screen at 60 fps. Red Dead Redemption, TUNIC, both Ori games, Metroid Prime 4: Beyond, The Binding of Isaac: Rebirth, PRAGMATA, Diablo III, Diablo II: Resurrected and Nintendo Switch Sports Resort are newly playable. The Metal compiler remains **32023.922**. Every game translates its shaders again at its next build, and installed game apps keep their engine until rebuilt. NX Library starts games without the engine's own settings window, so the engine's new cloud-save question does not appear yet. See the [engine review](docs/history/engine-upgrades/2026-11-12-79741184-8a5c5e7e-review.md).

## 0.1.4.2 — 2026-11-09

### Fixed

- **The session card fits after a short session.** A game played for under a minute showed "Less than a minute" twice, which pushed the card's words past its left edge. It now says **<1m**, like the other times (10m, 34h 5m).
- **The update dialog no longer asks to update an Xcode that is current.** It read the installed Xcode as "Xcode 27.2", took it for an older version, and said "New portings need Xcode 27.2; this Mac has Xcode 27.2". The warning now appears only when Xcode really is older. The update itself was never blocked.
- **A full disk is no longer mistaken for missing keys.** A game that runs out of space while its Mac app is packed now offers **Open Storage**. Failures on NUP files and extracted dumps no longer blame keys they do not need. Based on [@eduardomozart’s #13](https://github.com/Bium23/NxLibrary/pull/13).
- **Play waits for the game's icon.** If its app is being signed with a new icon, **Play** shows **Preparing** and starts it when ready. **Cancel** cancels the launch while letting the icon finish safely. A failed icon update does not launch the game.

### Changed

- **Updated nxnative to `79741184`.** Upstream reports fewer Ocarina of Time startup and first-draw stalls, lower memory use, lighting/fog/foliage fixes, improved frame pacing and safer pipeline reuse. Rebuilt games can offer Switch 2 controllers over Bluetooth in **Game options → More settings → Controls**, and supported profiles offer 120 fps through **Frame rate**. Cloud sync avoids overwriting saves changed after launch; other fixes cover controller rumble, H.264 movies, bracketed folder names and multi-program DLC. The Metal compiler remains **32023.922**. The next rebuild updates shader data as needed; existing game apps keep their engine until rebuilt. See the [full engine review](docs/history/engine-upgrades/2026-11-09-bd979ced-79741184-review.md) for per-game support and validation limits.
- **Choose where a game icon changes.** **Change artwork → Icon → Icon location** offers **Only here** or **Use on the Mac** for every game, including Switch 2 NUPs and dumps without an original icon. **Only here** keeps the image inside NX Library and restores the original app icon (or its absence). The choice survives restarts and rebuilds; existing libraries keep their previous behavior until you make a new choice.
- **Automatic keeps your icon location choice.** It removes the personal image and uses the game's own icon, then available Title DB artwork. An app without an original icon can use the online image when its location choice allows it. Cached artwork works offline; if no replacement is found, the old personal image is removed and the original or standard macOS icon remains. The picker and finished build log explain when no icon is available. Missing artwork does not prevent Play.
- **Long builds are easier to follow.** Stage times count up while a stage runs and show hours beyond one hour, as do time estimates. Counters include a percentage. **Pipeline archive** reports batches the engine has confirmed ready, including reused batches, and estimates the remaining compilation when it has a measured rate. An unsupported log format leaves the stage indeterminate. Based on [@eduardomozart’s #11](https://github.com/Bium23/NxLibrary/pull/11), with pipeline tracking revised to ignore old caches and in-flight compiler files.

## 0.1.4.1 — 2026-11-07

### Added

- **Session card.** When you close a game, a card in the top right says how long you played this time and in total, over the game's faint art with its logo, as in Selene. It waits until NX Library is in front, stays 8 seconds and takes no input. Sessions under 10 seconds show none. Switch: Settings → Games → **Session card** (on by default).
- **Back to NX Library when a game closes.** A game you quit while playing it brings NX Library back to the front, in its own Space, instead of leaving you wherever macOS chooses. If you had moved to another app while the game ran, or another game is still open, NX Library stays where it is.

### Changed

- **Mods that need a loader are left out.** Some GameBanana file mods list requirements on their page: a loader or a PC tool (exlaunch, Skyline, ARCropolis, TKMM, a mod manager, TotK Recomp, ReShade). The engine runs none of them, so such a mod would install and then not work, or break the game. NX Library now reads those requirements and doesn't list the mod. A tool the author only recommends doesn't hide it.
- **A mod's panel shows its requirements,** such as the game version it was made for or another mod it needs, under its version line, so a mismatch shows before the download. Notes about a modded Switch or an emulator are left out.
- The DMG is made with `diskutil image`, as macOS 26 asks.
- Updated the pinned nxnative engine to `bd979ced`. Ocarina of Time (Switch 2) loses the dotted rows across fog and light, the holes in the ground, Kokiri Forest's white blotches and the wrong colours of the Poe Sisters' and Phantom Ganon's paintings; its first start now prepares its pipelines before the first frame, it uses less memory, and its foliage draws without flashing white. Upstream also reports fixes for Donkey Kong Bananza's ambient occlusion, Mario Kart World, Mario Kart 8 Deluxe's shader build time, Super Smash Bros. Ultimate's first start, Hyrule Warriors: Age of Calamity's cutscenes, The Great Ace Attorney Chronicles, Monster Jam Steel Titans 2, Little Nightmares II, Ori and the Will of the Wisps, Tetris 99, Pokémon Friends, Splatoon Raiders and Cuphead 1.3.7; DRAGON BALL: Sparking! ZERO now plays, and Pikmin 4 runs at 60 fps (up to 120 on the Mac, in **Game options → Frame rate** after a rebuild). Two identical controllers over USB are two players, 30 fps in full screen is steadier, and a NUP is no longer unpacked again when it hasn't changed. Rebuilt games get **Press a button to join** in **Game options → Controls**. The Metal compiler is the same; every game translates its shaders again at its next build, and installed apps keep their engine until rebuilt.
- **Game files are read by what they contain.** The engine now takes each game file's title and version from inside the file, not from its name, and NX Library does the same when you add games, so both agree on the version to build. A file named with the wrong `[v…]` tag is no longer a problem, and a base game that is already version 1.1.0 builds as such. Games added before this version rebuild without asking you to add their files again.

### Fixed

- **.NET in your home folder is found.** Setup and builds now also look for .NET in `~/.dotnet`, where Microsoft's install script puts it, as the engine does. Before, Setup said .NET was missing.
- **The newest engine can be updated in place.** While you use **Newest engine** (Settings → Engine) and nxnative main moves on, **Check** now offers **Update** beside **Back to tested**, saying how many commits newer main is. With the keyboard or a controller, Left and Right move between the two buttons and Return or A presses the one in focus. In the upstream list, the commit you are on is tagged **In use** in green and those above it **New** in orange. Before, the only way forward was back to the tested engine and then **Use newest** again. A main that needs another Metal compiler is still refused.
- **A mod you installed from GameBanana always shows in the game's Mods band,** with **Update** when its author replaced the file. Before, it vanished while GameBanana left it out of the game's list (as it can while an update waits for approval) or when it was past the band's first twelve mods.
- A library file that can no longer be read is kept beside it as `library.json.damaged-…` instead of being written over by the next save when there was no backup.
- When NX Library cannot save the library (a full disk, for example), it now says so instead of losing recent changes at the next start in silence.
- The private copy of `prod.keys` is created readable only by you from its first byte, not made private just after it is written.
- A game's total play time and last played date no longer shrink after many sessions. NX Library keeps only the latest 200 sessions; older ones now count toward each game's total instead of disappearing from it. Play time already lost before this fix can't be recovered.

## 0.1.4 — 2026-11-06

### Added

- **Mods.** Put file mods (a folder with `romfs` inside) into a game's mods folder, turn them on in the game's new **Mods** band or in **Game options → Mods**, and play: no rebuild. The order decides which mod wins when two change the same file, and **Remove** moves a mod to the Trash. Mods that patch code (`exefs`, such as 60 fps patches) don't work with the engine.
- **Mods from GameBanana.** A game's **Mods** band also lists the GameBanana mods that work with the engine (file mods only). Open one to see its images, author and version, and press **Install**: it downloads into the game's mods folder and is on at the next launch. **Update** appears when the author replaces the file. When the game's GameBanana page isn't certain, the band asks once; **Wrong game?** picks another. Every mod links to its page on GameBanana.
- **Cheats or mods.** A line under the Cheats panel’s title tells them apart: cheats change values while you play, for one version only; new items, looks or gameplay are mods.
- **Cheats on imported games.** A game added from an app built elsewhere no longer asks for a rebuild when its engine already has cheats: NX Library reads the engine version the app carries.
- **Mod store.** A new **Mods** card in Spotlight's row. Go down from it into a store of the mods that work with your games: a large Featured banner, the most popular mods for your games, a row per category (characters, worlds, graphics, music, interface, gameplay) and a row for each of your games, last played first. Sort by Popular, Most liked, Newest or Recently updated at the top. It opens at once from what it found last time and checks GameBanana again in the background. The card shows the art of the best mods, and the background glides to gold while it is selected. Hide the card in **Settings → Spotlight** or with its Y menu.
- **Game app icons follow your Icon choice.** A game whose app has no icon (Switch 2 games and dumps) shows the Icon you choose in **Change artwork** in Finder and the Dock. For a game with its own icon, a question after choosing lets you use yours on the Mac too. The icon stays after a rebuild, and **Automatic** brings back the game's own. Updating a large game's app takes about a minute.

### Changed

- Updated the pinned nxnative engine to `b2d46b86`. Ocarina of Time (Switch 2) no longer crashes at the first note of the ocarina and runs lighter in the village; a NUP or a dump with damaged files now stops the build with **Some game files are damaged** and **Port anyway**, instead of making a game that reloads an asset for ever (the check reads the files once, about 16 s for Ocarina of Time). Sonic Superstars gets a provisional profile. Since `04df08d4`: New game profiles: Kirby Air Riders and Ocarina of Time (Switch 2, from a NUP), ŌKAMI HD and Minecraft Dungeons II. Upstream also reports fixes for games such as Trails in the Sky 1st Chapter and Just Dance (a crash at launch), Super Mario Galaxy 2 (the picture shape of its cutscenes) and Super Smash Bros. Ultimate 13.0.5 (a build stopped on its offline pages). A game's shader cache and shader libraries are now one file each, so a build writes far fewer files. The Metal compiler is the same; every game translates its shaders again at its next build, and installed apps keep their engine until rebuilt.
- The first build of a game after this update first moves its shader cache into the engine's new one-file format. The porting shows **Updating shader cache** meanwhile instead of a time estimate; on a large cache or an external drive it takes longer.
- The intro shows only the moving background, without the app icon.
- Game options tell the two upscalers apart: **MetalFX upscaling** enlarges the finished picture to your screen, while **Game's upscaler** (only in games with an upscaler of their own, such as Donkey Kong Bananza) keeps that upscaler or swaps it for MetalFX's, which is faster. Both can be on. Rows with an explanation show an info button beside them: click it, or press Y on the focused row.
- The mod store's rows show a small arrow at their right end while more mods are hidden past the edge.

### Fixed

- Spotlight's genres leave and come back with the game's buttons when you move to another game, instead of staying on screen.
- Games build on the drive their app goes to. With the **Game apps** folder on an external drive (APFS or Mac OS Extended), the extracted game, the shader cache and the new app stay on that drive, in a hidden `.nxlibrary-build` folder: the Mac's own disk needs no free space for the build, and the finished app is moved into place instead of copied. A game whose build files were on the Mac's disk moves them at its next rebuild and frees that space. On an exFAT drive builds still use the Mac's disk, and the space warning says why.
- Moving between games no longer makes the background art jump or flash for an instant.
- In the mod store, each category's icon sits level with its title, and the row titles are larger.
- The Mods band under **About this game** no longer scrambles its tiles when you scroll quickly: they move as one grid.
- The GameBanana mods in a game's **Mods** band come in calmly: a first row beside **Add mods**, then the rest together, each with its picture already loaded, fading in as a group instead of one tile at a time.
- **Read more** in a mod's panel sits right under the description and opens all of it; the files, under their own **Files** title, move down. A mod with a long description or many files no longer runs off the screen: the panel scrolls with the wheel or the trackpad, Up and Down read on before moving to the next row, the edges fade where there is more, and a thin bar shows where you are.
- Installing one file of a mod with several no longer shows every file as downloading: only the file you chose shows its progress and result, and the others wait until it ends.
- The mod store's rows sit closer together.
- Cards no longer shake in a quick run of presses: the Add Game card's icon, and a game's lock or build progress, move with their card as it grows and glides, in Spotlight and in Collection.
- Spotlight's and Collection's rows move as one piece: cards coming in at the edge no longer drift into line with their neighbours, and a quick run of presses glides on instead of surging at every press.
- In a quick run of presses in Spotlight, the card you reach no longer pulls away from the card on its right or runs over the one on its left for an instant: every card grows, shrinks and slides on the same glide, so the gaps between them hold. A selection that jumps several cards now glides across the cards between.
- The Mods card no longer changes its art when you select it: the cover at launch is the one the store picks, and new art crossfades in whole, never one square at a time.
- NX Library no longer keeps a quarter of a core busy while it sits still. The selected card's ring and shine now run in Core Animation, as smooth as before, instead of being redrawn by the app at the screen's rate.
- macOS no longer turns Game Mode on for NX Library itself: it is a launcher, not a game, and Game Mode lowers the priority of background work such as builds. Games keep Game Mode off as the engine sets it, because it holds the GPU at its lowest clock after a few minutes. If macOS already remembers NX Library as a game, turn it off once in full screen: Command-Esc, Game Overlay, Game Mode.

## 0.1.3.3 — 2026-11-05

### Fixed

- Extracted games (dumps) are recognised in every layout the engine accepts. Before, only a folder holding `base/exefs` and `base/romfs` worked, and choosing the `base` folder itself said "No NSP, XCI, NSZ, XCZ or NUP files were found in this folder". Now these work too:
  - a folder with `exefs` and `romfs` directly in it (the `base` folder, or what `nup extract` writes); a `base` folder inside a dump with updates or DLC brings them along;
  - a dump with only an update (`updates/<version>/`), played as the whole game like a NUP without a base game;
  - a `base` with only its code, when an update has the RomFS.
- A folder with no game says what NX Library looks for, extracted folders included.

## 0.1.3.2 — 2026-11-05

### Fixed

- Games and updates for system 22.0.0 and later, whose code Nintendo compresses with ZBIC (its own zstd variant), now build. Before, the porting stopped with "The engine needs the zbic package to read this game's code", even after `pip install zbic`: NX Library uses only its built-in Python, which lacked the package. The built-in Python now includes zbic 1.0.1.post1 (GPLv2; its source ships in `Runtime/sources/`), and Setup checks it with the other modules.
- NSZ and XCZ files build without a separate nsz install. The engine converts them with the nsz tool, which the built-in Python lacked, so they worked only where nsz happened to be installed. The built-in Python now includes nsz 5.0.0 and its dependencies.
- Setup and the build check test every package and tool the engine needs (zbic, nsz and `make` too), so **All set** no longer appears when one is missing.
- A game built with a Language it does not have explains it and points to Game options (Game Default or one of the game's languages), instead of "The porting stopped".
- A package too damaged for Port anyway (cut off, or its own tables fail their hash check) asks for a new dump or download and no longer offers Port anyway.

## 0.1.3.1 — 2026-11-05

### Fixed

- Add Game accepts Switch 2 NUP files that hold only updates, as the engine does. Before, such a file stopped with "The NUP file could not be read: AttributeError: 'NoneType' object has no attribute 'meta'". Review lists the file's updates (the newest is selected; one always stays selected) and its DLC, and notes **No base game in this NUP**: the selected update is played as the whole game, and if the game stops on missing files, a NUP that includes the base game is needed.

## 0.1.3 — 2026-11-05

### Changed

- **Game options follow each game's build.** For games built with a current engine, NX Library keeps your choices where the game itself keeps them (its saved choices), so a change made in the game's own settings window, opened from Finder, shows in NX Library, and NX Library's choices apply from Finder too. Only choices that differ from the game's tested default are kept, so a rebuild with better defaults reaches you. Rows appear only when the game offers them: Frame rate (with 120 fps where a game supports it) replaces the 60 FPS switch, a new Game's upscaler row appears where available, and the other settings a game offers are under **More settings**. Your existing choices are moved over automatically; lines you wrote yourself in `env.txt` stay and are shown as fixed. Games built with an older engine keep working as before until rebuilt. Thanks to PR #1 for showing that Game options should read the game's own settings list.
- Switch 2 games get their description, genres, background and cover automatically: the Nintendo store's Switch 2 pages are used, and a cover GameTDB lacks is taken from TheGamesDB.
- Switch 2 games show **Nintendo Switch 2** as their platform.
- Updated the pinned nxnative engine to `4a0551e4`: fixes and updated profiles for games such as Super Mario Odyssey, Breath of the Wild, Tears of the Kingdom and Donkey Kong Bananza, new Switch 2 profiles, Mac apps no longer held at low GPU clocks by Game Mode, and work folders that stop growing. Certified Metal `32023.922` and Xcode 27.2 remain the requirements. Existing apps receive the new runtime only when rebuilt, and every game rebuilds its shaders at its next build. After a game is rebuilt and played with this engine, an older build of that game may not read some of its saves.
- A build stage that finishes with a warning shows ⚠ instead of ✓, and **Ready to play** explains it. The engine uses it when a game's pipeline archive cannot be made: the app is still built, and the game prepares its shaders when it first needs them.
- NUP files and extracted folders for a game the engine has no profile for are accepted: the engine makes a provisional one. Review shows **Not tested with this engine yet** for any source without a profile, NSP included, because the porting may stop or the game may not start. A folder without a profile is named after itself.
- The controls guide lists quitting a game with the controller: hold Home for 2 seconds, then A, in games built with the current engine.
- Release notes in the update dialog are easier to read: section headings, and each item with a dot and aligned wrapped lines. Updates after 0.1.3 show their notes this way.
- Development builds show the version in progress, marked **(development build)**, instead of 0.1.0. They never offer app updates.

### Added

- **Newest engine.** Settings → Engine can switch to nxnative's newest `main` before NX Library has tested it, for players who want new engine fixes early. It is your choice, never automatic: an orange dot and one sentence say it is not yet tested by NX Library, it usually works but something may not, and its new features reach NX Library in a future version. The untested-toolchain override stays on and builds are recorded as untested; **Back to tested** returns to the tested engine (also from Setup), and games you built keep playing. It is not offered when `main` needs a different Metal compiler, which needs a newer NX Library. Setup still installs the tested engine and shows your choice without treating it as a problem.
- **Switch 2 NUP files.** Add Game accepts a `.nup` file, chosen on its own or as the only one in a folder. Review lists its base game, updates and DLC: one update is chosen at a time, and every DLC in the file is included, as the engine builds it. A NUP that carries the game's icon gives the app that icon; a plain dump folder still builds without one.
- **Browse LaunchBox and SteamGridDB in Change artwork.** Two **Browse online** tiles, right after Automatic, open a source's own grid, as the Theme screen browses wallpaper sites: the search starts with the game's name and can be changed, results follow the open tab (Cover, Background, Icon, Logo), each image shows its kind and region (LaunchBox) or its author (SteamGridDB) and its full size, and X opens the game's page on the source. The grid loads small previews; the full image is downloaded only when you choose it. SteamGridDB needs your free API key: without one, its tile asks for it first (it can also be added in Settings → Look). The key stays on this Mac in a private file and is sent only to SteamGridDB; only still images are listed, and art tagged NSFW, humor or epilepsy is left out.
- **Screenshots for Switch 2 games.** When Title DB has no screenshots for a game, LaunchBox's gameplay screenshots are used at full size, in Spotlight and Details (credited there as **Screenshots · LaunchBox**). They are looked up with the game's other details, when you select or open it, once per game; the answer is kept for 30 days. Library scans never ask.

### Fixed

- Refreshing the library no longer takes minutes for large game apps on an external drive: app sizes are measured the way `du` does, and each measured size is kept even if you quit during the scan (issue #2).
- The Cheats switch and **All off** no longer show an error for a game that has no cheat file yet.
- The Collection card in Spotlight now says "in one row": Collection is a single row of covers, not a grid (issue #3).

## 0.1.2 — 2026-11-03

### Added

- **Check for Updates…** in the macOS app menu, using the same dialog as About: checking, release notes, up-to-date results, errors and download progress, with keyboard/controller support.
- **Start in fullscreen** in Start-up settings, applied at the next launch and kept separate from game display options.

### Changed

- Updated the pinned nxnative engine to `b64a5ff0`: audio-start and memory-alignment fixes, renderer/shader corrections, updated game profiles and lower shader-build memory use. Certified Metal `32023.922` and Xcode 27.2 remain the requirements. Existing apps receive the new runtime only when rebuilt.
- Native menus wait until they close before opening screens and keep the library selection still while active. Game Details follows Spotlight’s existing page, Game Options uses its normal overlay, and unavailable commands are disabled. The upstream changelog stays in Engine settings; the duplicate native View menu is removed.
- The launcher uses one window; File → Add Game replaces the unsupported New Window command.
- **Scan game apps** in Library settings combines existing-build discovery and library refresh into one action.
- Shader-cache cleanup is shown as an activity without an estimated remaining time.

- Existing nxnative apps are discovered inside subfolders of the selected Game apps folder. Scans have depth and directory limits, skip app contents and explain skipped folders in Library settings while retaining the saved library.
- The pointer hides after three seconds without movement in the fullscreen launcher. Moving the mouse reveals it; keyboard/controller navigation keeps it hidden. Native system panels and leaving fullscreen or the app restore it.

### Fixed

- When multiple builds of a title are discovered, library refresh keeps the installed app and its own metadata together. Existing references outside the newly selected folder remain intact while the app exists.
- New engine diagnostics explain outdated keys with the required firmware when known, and distinguish a missing package ticket from a key-file problem.

## 0.1.1 — 2026-11-02

### Changed

- Updated the pinned nxnative engine to `65501fbb`, including AV1 movie decoding with an automatic dav1d fallback, shader-cache and texture-lifetime fixes, more robust rewriting and updated game profiles. Xcode 27.2 and certified Metal `32023.922` remain the requirements.
- Existing game apps remain playable. Setup prepares the new engine; rebuilding a game applies it to that game. No new everyday settings are required.

## 0.1.0 — 2026-11-02

First public alpha for Apple-silicon Macs, with a DMG for installation and a ZIP for app updates. See the [release notes and downloads](https://github.com/Bium23/NxLibrary/releases/tag/v0.1.0).

### Added

- Two-step setup: **Get ready** for tools and keys, then **Your games** for the app folder, existing games and a first source-file or folder choice. **Skip for now** is remembered; interrupted setup resumes, and both steps can be reopened from Settings without resetting the library.

- Public GitHub app-update channel on `Bium23/NxLibrary`, without a separate user login. Packaged release copies can offer, download, verify and install newer versions.

- Integration for nxnative `163a9905`: extracted-folder inputs without keys, registered-profile checks, multi-title package selection, bundled-content review and unique source-size accounting.

- A native macOS library with Spotlight, Collection, search, favourites, hidden games and game details.
- Guided Setup and local nxnative builds from user-supplied sources, with base/update/DLC review, progress, logs and cancellation. Existing game apps can be imported and played without their sources.
- Per-game launch options, artwork and metadata; library themes, wallpapers, interface sounds and keyboard/controller navigation.
- Local save backups, folder-import previews and restores, including recovery after an interrupted replacement.
- Cheat-file import and per-cheat switches, with changes applied at the next launch.
- Selene-style setup and error dialogs, separate Library and In game controls guides, and a brief **Imported successfully** notice after verified save imports.
- An illustrated user guide with screenshots and planned next steps, an architecture guide, a file catalog, contribution and security policies, publication checks and continuous integration.

### Changed

- Add Game accepts individual NSP/XCI/NSZ/XCZ files as well as folders. File picks stage only the selected packages and preserve the global Game files folder. A first single-title selection opens Review; multi-title scans require an explicit choice. Key rescans retain update/DLC selections, and cancelling or discarding a draft preserves folder preferences.
- An empty Spotlight initially focuses Add Game; Collection keeps an **Add your first game** prompt after setup is skipped.

- **Game apps** is the single folder for existing nxnative apps and new builds, chosen in Setup or Settings → Library (default `~/Applications`). Changing it does not move installed games; rebuilds update the existing app where it is. Review and disk checks use the actual destination, and disconnected or read-only folders stop installation while preserving a ready build for retry. **Game files** remains separate and optional.
- Unavailable games keep their library entry and use the existing blurred, locked artwork with a short reason. Missing apps no longer send the primary action to Attach sources; missing inputs disable rebuilding while existing apps remain playable.

- New-game defaults and each game's **Next launch** settings have explicit scopes. Rebuild review retains the selected title's saved options; **Use new game defaults** copies defaults once.
- The Saves page keeps one **Backup folder** row showing the latest backup's date and time. Imports use a centred From → To preview with outlined paths and a subtle directional animation.
- The engine is pinned to `163a9905`, with Xcode 27.2 and certified Metal `32023.922`. Adoption and verification are recorded in the [2026-11-02 upgrade note](docs/history/engine-upgrades/2026-11-02-2716f78-163a9905-review.md); newer upstream commits are not adopted automatically. The main app replaces the separate EnginePreview launcher.
- App-update preparation and background snapshot preparation run outside the main UI work. Source builds do not update themselves; packaged releases use the project's public GitHub release channel.

### Fixed

- Automatic controller prompts discard shape-only variants such as `capsule.portrait` and use the controller brand's readable symbols. Collection/Menu prompts no longer accept those shapes as black filled badges; meaningful PlayStation face-button glyphs remain unchanged.

- Missing configured folders remain remembered, and a folder selected during the startup scan is scanned before results are published. Unbuilt workspaces and active portings are no longer mistaken for missing installed apps during refresh.

- A saved untested-toolchain override can be turned off after the gate becomes certified. Restaged source workspaces discard deselected links and empty DLC containers while preserving their build cache. Sources that require new engine capabilities cannot silently rebuild through an older engine.

- Library scans preserve pending installations and previous build failures. Ready builds can be installed again after an installation failure without recompiling.
- Game apps and development app builds are installed through a staged, atomic replacement. A running game delays replacement of its app.
- Ryujinx save imports recognise the complete committed save tree even when a nested folder was selected, validate title metadata and retain all save slots. The import flow is shared across titles; game/version compatibility still applies.
- Save snapshots preserve guest-name metadata, and interrupted imports recover before Play. Import previews and refresh status no longer add shifting rows to the page.
- Cloud sync set to Off is reapplied before launch. Settings writes report failures with Retry; unreadable preferences are preserved before defaults are saved.
- Build events containing UTF-8 characters split across pipe reads are retained, including the final line at end of output.
- Settings rows with identical labels remain independently reachable. Intro, controls, dialogs and Reduce Motion handling have been aligned with the shared interface components.

### Security

- Updates require a GitHub-hosted asset with a valid digest and bounded size, reject unsafe paths and bound actual decompressed output while extracting to staging. The sealed app signature is verified before replacement. Failed update checks do not suppress retries for a full day.

- Managed key replacement preserves the existing file on failure and enforces private `0600` permissions. Key values are never included in diagnostics.
- Cheat title IDs and downloaded background filenames are validated. Custom cheat destinations require confirmation.
- .NET installer downloads verify their expected hash and restrict download hosts and redirects.
- App updates and save operations exclude each other. Publication checks reject recognised private/game-content paths and secret patterns; bundled runtime metadata is checked against `engines/nxnative/runtime.lock` before packaging.

Verification details and remaining distribution checks are recorded in the [development guide](docs/working-on-it/development.md). Automated checks do not certify game compatibility, visual behaviour or a first installation on another Mac.

<!-- When the first release is actually published, move the relevant entries under
     a heading such as "## [0.1.0] - YYYY-MM-DD", add its real release link, and
     leave a fresh Unreleased section above it. Do not date a release in advance. -->

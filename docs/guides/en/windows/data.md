---
title: What Oort reads, writes and sends
system: windows
topic: data
order: 14
minutes: 2
tried: Tested on a fresh GitHub machine with invented games, a simulated Steam client and simulated services. A player launched a game on their PC with alpha.1 but hasn’t done so with this version.
captures: settings-integrations, settings-about, setup-online
---

## Reads
<!-- step reads code 7b5fad9f:apps/pc/ui/app.js 7b5fad9f:apps/pc/companion/SteamShelf.swift 7b5fad9f:apps/pc/companion/ProgramFile.swift -->
Oort reads the folders and programs you add. It also looks for the programs’ names and icons. If Steam is on, it reads its lists of installed games and its pictures, without reading your account or saves.

![Settings › Integrations](../../media/windows/settings-integrations.en.webp)

## Writes
<!-- step writes code 7b5fad9f:apps/pc/companion/Store.swift 7b5fad9f:apps/pc/companion/Places.swift -->
With 0.6.2 or earlier, Oort writes to `%LOCALAPPDATA%\io.github.sofianbll.oort-nx.desktop`; with 0.6.3 or later, it writes to `%LOCALAPPDATA%\app.oortnx.desktop`, or to the old folder if copying the data fails. Oort can also write to the settings files a recompiled game declares, but it does not write to Steam’s files.

![Settings › About in Windows version 0.6.2](../../media/windows/settings-about.en.webp)

## Sends
<!-- step sends code 7b5fad9f:apps/pc/ui/app.js 7b5fad9f:apps/pc/companion/Online.swift 7b5fad9f:apps/pc/src-tauri/src/online.rs -->
The information lookup makes no requests while it’s off. When it’s on, it uses the game’s name, Steam ID or your language, depending on the service. The Steam store, Wikidata and Wikipedia can see your IP address when Oort contacts them.

![The guided setup asking whether to look up game information online](../../media/windows/setup-online.en.webp)

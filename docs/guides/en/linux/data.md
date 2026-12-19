---
title: What Oort reads, writes and sends
system: linux
topic: data
order: 14
minutes: 2
tried: Tested on a fresh GitHub machine running Ubuntu 24.04, with invented games and a simulated Steam client. Never tested on a player’s computer.
captures: settings-integrations, settings-about, setup-online
---

## Reads
<!-- step reads code 7b5fad9f:apps/pc/ui/app.js 7b5fad9f:apps/pc/companion/SteamShelf.swift 7b5fad9f:apps/pc/companion/ProgramFile.swift -->
Oort reads the folders and programs you add, including a program’s name and icon if available. If Steam is on, Oort reads its lists of installed games and its pictures, without reading your account or saves.

![Settings › Integrations (captured on Windows)](../../media/windows/settings-integrations.en.webp)

## Writes
<!-- step writes code 7b5fad9f:apps/pc/companion/Store.swift 7b5fad9f:apps/pc/companion/Places.swift -->
With 0.6.2 or earlier, Oort writes to `~/.local/share/io.github.sofianbll.oort-nx.desktop`; with 0.6.3 or later, it writes to `~/.local/share/app.oortnx.desktop`, or to the old folder if copying the data fails. Oort can write to settings files declared by a recompiled game, but it does not write to Steam’s files.

![Settings › About in version 0.6.2 (captured on Windows)](../../media/windows/settings-about.en.webp)

## Sends
<!-- step sends code 7b5fad9f:apps/pc/ui/app.js 7b5fad9f:apps/pc/companion/Online.swift 7b5fad9f:apps/pc/src-tauri/src/online.rs -->
Oort makes no requests about your games while online information is off. Depending on the service, Oort sends the game’s name, Steam ID or your language. The Steam store, Wikidata and Wikipedia can see your IP address when Oort contacts them.

![The guided setup asking whether to look up game information online (captured on Windows)](../../media/windows/setup-online.en.webp)

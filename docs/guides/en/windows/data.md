---
title: What Oort reads, writes and sends
system: windows
topic: data
order: 14
version: 0.1.0-alpha.2
minutes: 2
tried: Tried on a fresh GitHub machine, with invented games, an invented Steam and invented services. A player started a game on their PC with alpha.1, not yet with this one.
captures: settings-integrations, settings-about, setup-online
---

## Reads
<!-- step reads code 7b5fad9f:apps/pc/ui/app.js 7b5fad9f:apps/pc/companion/SteamShelf.swift 7b5fad9f:apps/pc/companion/ProgramFile.swift -->
The folders and programs you add, with the name and icon in their file. If Steam is on: its lists of installed games and its pictures, never your account or your saves.

![Settings › Integrations](../../media/windows/settings-integrations.en.webp)

## Writes
<!-- step writes code 7b5fad9f:apps/pc/companion/Store.swift 7b5fad9f:apps/pc/companion/Places.swift -->
Its folder `%LOCALAPPDATA%\io.github.sofianbll.oort-nx.desktop` and the settings files a recompiled game declares. Nothing in Steam.

![Settings › About](../../media/windows/settings-about.en.webp)

## Sends
<!-- step sends code 7b5fad9f:apps/pc/ui/app.js 7b5fad9f:apps/pc/companion/Online.swift 7b5fad9f:apps/pc/src-tauri/src/online.rs -->
Nothing while information online is off. On: the game’s name or its Steam number, and your language, to the Steam store, Wikidata and Wikipedia, which see your internet address. The installer may ask Microsoft for WebView2.

![The question of the guided setup](../../media/windows/setup-online.en.webp)

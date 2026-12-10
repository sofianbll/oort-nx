---
title: Add your Steam games
system: windows
topic: add-steam
order: 5
minutes: 2
tried: Tested on a fresh GitHub machine with invented games, a simulated Steam client and simulated services. A player launched a game on their PC with alpha.1 but hasn’t done so with this version.
captures: setup-games, steam-shelf, steam-waiting, steam-back
---

## Turn Steam on
<!-- step on checked 7b5fad9f:apps/pc/tests/steam.js 7b5fad9f:apps/pc/tests/windows/prove.ps1 7b5fad9f:apps/pc/companion/SteamShelf.swift -->
In guided setup, under **Where are your games?**, leave **Steam** on if Oort found it. Later, open **Add game** and choose **Steam** if listed, or open **Settings › Integrations › All integrations › Steam**. Oort reads lists of installed games from Steam’s libraries without writing to them.

![Steam, with five invented games](../../media/windows/setup-games.en.webp)

## Find them
<!-- step shelf checked 7b5fad9f:apps/pc/tests/steam.js 7b5fad9f:apps/pc/tests/windows/prove.ps1 -->
Oort can use the pictures Steam already keeps on your computer. It skips tools, soundtracks and incomplete downloads it recognises. The game’s folder must be present.

![An invented Steam game in the library (picture in French)](../../media/windows/steam-shelf.fr.webp)

## Play
<!-- step play checked 7b5fad9f:apps/pc/tests/steam.js 7b5fad9f:apps/pc/tests/windows/prove.ps1 7b5fad9f:apps/pc/src-tauri/src/steam.rs -->
Choose **Play** to ask Steam to start the game. Oort waits for it to start, including while Steam updates it. If Oort is still waiting after four seconds, choose **Cancel** to stop waiting.

![Waiting for Steam to start the game (picture in French)](../../media/windows/steam-waiting.fr.webp)

## Come back
<!-- step back checked 7b5fad9f:apps/pc/tests/steam.js 7b5fad9f:apps/pc/tests/windows/prove.ps1 -->
Quit the game. Oort comes back and records your play time. The test uses a fake Steam client.

![Oort after the game (picture in French)](../../media/windows/steam-back.fr.webp)

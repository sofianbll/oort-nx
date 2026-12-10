---
title: Add your Steam games
system: linux
topic: add-steam
order: 5
minutes: 2
tried: Tested on a fresh GitHub machine running Ubuntu 24.04, with invented games and a simulated Steam client. Never tested on a player’s computer.
captures: setup-games, steam-shelf, steam-waiting, steam-back
---

## Turn Steam on
<!-- step on checked 7b5fad9f:apps/pc/ui/app.js 7b5fad9f:apps/pc/tests/linux/prove.sh 7b5fad9f:apps/pc/companion/SteamShelf.swift -->
In guided setup, under **Where are your games?**, leave **Steam** on if Oort found it. Later, open **Add game** and choose **Steam** if listed, or open **Settings › Integrations › All integrations › Steam**. Oort reads lists of installed games from Steam’s libraries without writing to them.

![Steam, with five invented games (captured on Windows)](../../media/windows/setup-games.en.webp)

## Find them
<!-- step shelf checked 7b5fad9f:apps/pc/ui/app.js 7b5fad9f:apps/pc/tests/linux/prove.sh -->
Oort can use the pictures Steam already keeps on your computer. It skips tools, soundtracks and incomplete downloads it recognises. The game’s folder must be present.

![An invented Steam game in the library (picture in French)](../../media/linux/steam-shelf.fr.webp)

## Play
<!-- step play checked 7b5fad9f:apps/pc/ui/app.js 7b5fad9f:apps/pc/tests/linux/prove.sh 7b5fad9f:apps/pc/src-tauri/src/steam.rs -->
Choose **Play** to ask Steam to start the game. Oort waits for it to start, including while Steam updates it. If Oort is still waiting after four seconds, choose **Cancel** to stop waiting.

![Waiting for Steam to start the game (picture in French) (captured on Windows)](../../media/windows/steam-waiting.fr.webp)

## Come back
<!-- step back checked 7b5fad9f:apps/pc/ui/app.js 7b5fad9f:apps/pc/tests/linux/prove.sh -->
Quit the game. Oort comes back and records your play time. The test uses a fake Steam client, without Proton.

![Oort after the game (picture in French)](../../media/linux/steam-back.fr.webp)

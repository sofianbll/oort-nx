---
title: Play and come back
system: linux
topic: play
order: 6
minutes: 3
tried: Tested on a fresh GitHub machine running Ubuntu 24.04, with invented games and a simulated Steam client. Never tested on a player’s computer.
captures: launch, back, missing:library-playing, running
---

## Start
<!-- step play checked 7b5fad9f:apps/pc/src-tauri/src/lib.rs 7b5fad9f:apps/pc/tests/linux/prove.sh -->
Choose **Play**. Oort shows the game’s name at launch and minimises if the game stays open. For a Steam game, Oort waits for Steam to start it.

![The launch screen (picture in French)](../../media/linux/launch.fr.webp)

## Come back
<!-- step back checked 7b5fad9f:apps/pc/src-tauri/src/lib.rs 7b5fad9f:apps/pc/tests/linux/prove.sh -->
Quit the game to return to Oort. If **Session card** is on, Oort shows **Session ended** and how long you played. If Oort detects an error when the game closes, it shows a dialog instead.

![Oort after the game (picture in French)](../../media/linux/back.fr.webp)

## Go back to the library during a game
<!-- step library code 9d232f3a:apps/pc/ui/app.js 77b2b4a1:apps/pc/src-tauri/src/lib.rs -->
Switch to the Oort window from your desktop, then press **B**. The library opens on the running game, whose tile carries a mark. Choose **Resume** to go back to the game. Under Wayland, or if Oort finds no window for the game, Oort minimises instead. In the Steam Deck’s game mode there is no **Resume**: switch windows with the Steam button.

Close the game before you start another one, quit Oort, change profile, turn Steam off, or remove the game or its folder. Oort tells you which game to close.

If the game’s own launcher closes after handing over to another program, Oort may count the game as over while you’re still playing.

<!-- missing library-playing: The library with the running game marked, Resume and Close Game. -->

## Close a stuck game
<!-- step close checked 7b5fad9f:apps/pc/ui/app.js 7b5fad9f:apps/pc/tests/play.js -->
In Oort, choose and confirm **Close Game** after four seconds, at the risk of losing unsaved progress. While Oort waits for Steam to start the game, **Cancel** stops waiting without confirmation. The **Home** button does not reopen Oort from within a game.

![The Close Game button (picture in French) (captured on Windows)](../../media/windows/running.fr.webp)

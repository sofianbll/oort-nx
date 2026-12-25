---
title: Play and come back
system: windows
topic: play
order: 6
minutes: 3
tried: Tested on a fresh GitHub machine with invented games, a simulated Steam client and simulated services. A player launched a game on their PC with alpha.1 but hasn’t done so with this version.
captures: launch, session-card, missing:library-playing, running
---

## Start
<!-- step play checked 7b5fad9f:apps/pc/src-tauri/src/lib.rs 7b5fad9f:apps/pc/tests/windows/prove.ps1 -->
Choose **Play**. Oort shows the game’s name at launch and minimises if the game stays open. For a Steam game, Oort waits for Steam to start it.

![The launch screen (picture in French)](../../media/windows/launch.fr.webp)

## Come back
<!-- step back checked 7b5fad9f:apps/pc/src-tauri/src/lib.rs 7b5fad9f:apps/pc/tests/windows/prove.ps1 -->
Quit the game to return to Oort. If **Session card** is on, Oort shows **Session ended** and your play time. If you launched the game outside Steam and Oort detects an error, it shows an error message instead.

![The session card (picture in French)](../../media/windows/session-card.fr.webp)

## Go back to the library during a game
<!-- step library code 9d232f3a:apps/pc/ui/app.js 77b2b4a1:apps/pc/src-tauri/src/lib.rs -->
Switch to the Oort window from the taskbar, then press **B**. The library opens on the running game, whose tile carries a mark. Choose **Resume** to go back to the game. If Oort finds no window for it, Oort minimises instead.

Close the game before you start another one, quit Oort, change profile, turn Steam off, or remove the game or its folder. Oort tells you which game to close.

If the game’s own launcher closes after handing over to another program, Oort may count the game as over while you’re still playing.

<!-- missing library-playing: The library with the running game marked, Resume and Close Game. -->

## Close a stuck game
<!-- step close checked 7b5fad9f:apps/pc/ui/app.js 7b5fad9f:apps/pc/tests/play.js -->
In Oort, choose **Close Game** after four seconds and confirm, knowing that you may lose unsaved progress. If Oort is still waiting for Steam to start the game, **Cancel** stops the wait without asking for confirmation. The **Home** button does not reopen Oort from within a game.

![The Close Game button (picture in French)](../../media/windows/running.fr.webp)

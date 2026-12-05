---
title: Play and come back
system: windows
topic: play
order: 6
version: 0.1.0-alpha.2
minutes: 3
tried: Tried on a fresh GitHub machine, with invented games, an invented Steam and invented services. A player started a game on their PC with alpha.1, not yet with this one.
captures: launch, session-card, running
---

## Start
<!-- step play checked 7b5fad9f:apps/pc/src-tauri/src/lib.rs 7b5fad9f:apps/pc/tests/windows/prove.ps1 -->
Choose **Play**. The screen shows the game, then Oort steps aside. If the game goes through Steam, Oort waits for Steam to start it.

![The launch screen (picture in French)](../../media/windows/launch.fr.webp)

## Come back
<!-- step back checked 7b5fad9f:apps/pc/src-tauri/src/lib.rs 7b5fad9f:apps/pc/tests/windows/prove.ps1 -->
Quit the game as usual: Oort comes back in front. When **Session card** is on, it shows **Session ended** and how long you played; if the game stopped on an error, a window says so instead.

![The session card, at the top right (picture in French)](../../media/windows/session-card.fr.webp)

## Close a stuck game
<!-- step close checked 7b5fad9f:apps/pc/ui/app.js 7b5fad9f:apps/pc/tests/play.js -->
Go back to the Oort window: **Close Game** appears after four seconds, then asks you to confirm; what is not saved in the game is lost. While Steam prepares the game, the button says **Cancel** and asks nothing. The Home button is not supported in a game yet.

![The Close Game button (picture in French)](../../media/windows/running.fr.webp)

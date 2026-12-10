---
title: Play and come back
system: mac
topic: play
order: 7
minutes: 3
tried: Checked automatically with invented games. No real game started, no real Drive transfer and no real controller with this version.
captures: game-play, missing:session-card, players
---

## Start
<!-- step play checked 7b5fad9f:apps/mac/Tests/CatalogAppChecks/run_store_next_step.py 7b5fad9f:apps/mac/Tests/CatalogAppChecks/run_profiles.py -->
Choose a game, then press the main button. For a Switch game, this button may offer **Play**, **Build** or a download. It shows **Resume** when Oort detects that the game is running.

![An invented game, Play button (picture in French)](../../media/mac/game-play.fr.webp)

## Come back
<!-- step back code 7b5fad9f:docs/how-it-works/flows.md 7b5fad9f:PLAYER-GUIDE.md -->
Quit the Switch game; Oort comes to the front unless you’re in another app or another library game is running. The same applies to a Steam game launched from Oort. If your built game opens a menu with **Home**, use it to return without closing the game.

<!-- missing session-card: The session card, with an invented game. -->

## Play together
<!-- step together checked 7b5fad9f:apps/mac/Tests/CatalogAppChecks/run_players_screen.py 7b5fad9f:apps/mac/OortMac/Views/Players/PlayersScreen.swift -->
The **Players** screen places up to eight players. The game follows it only if its build supports it.

![The Players screen](../../media/mac/players.en.webp)

---
title: Play and come back
system: mac
topic: play
order: 7
version: 0.5.0-beta.3
minutes: 3
tried: Checked automatically with invented games. No real game started, no real Drive transfer and no real controller with this version.
captures: game-play, missing:session-card, players
---

## Start
<!-- step play checked 7b5fad9f:apps/mac/Tests/CatalogAppChecks/run_store_next_step.py 7b5fad9f:apps/mac/Tests/CatalogAppChecks/run_profiles.py -->
Choose a game, then press the main button. It says the next step: **Play**, **Build** or **Download**. While the game runs, it says **Resume**.

![An invented game, Play button (picture in French)](../../media/mac/game-play.fr.webp)

## Come back
<!-- step back code 7b5fad9f:docs/how-it-works/flows.md 7b5fad9f:PLAYER-GUIDE.md -->
Quit the game: Oort comes back in front, unless you moved to another app. On a recently built game, Home also offers to come back without closing it.

<!-- missing session-card: The session card, with an invented game. -->

## Play together
<!-- step together checked 7b5fad9f:apps/mac/Tests/CatalogAppChecks/run_players_screen.py 7b5fad9f:apps/mac/OortMac/Views/Players/PlayersScreen.swift -->
The **Players** screen places up to eight players. The game follows it only if its build supports it.

![The Players screen](../../media/mac/players.en.webp)

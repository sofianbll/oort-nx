---
title: Play and come back
system: mac
topic: play
order: 7
minutes: 4
tried: Automated checks used invented games. We did not launch a real game, transfer files on Google Drive or use a real controller with this version.
captures: game-play, missing:session-card, missing:who-is-playing, players, missing:who-plays
---

## Start
<!-- step play checked 7b5fad9f:apps/mac/Tests/CatalogAppChecks/run_store_next_step.py 7b5fad9f:apps/mac/Tests/CatalogAppChecks/run_profiles.py -->
Choose a game, then press the main button. For a Switch game, this button may offer **Play**, **Build** or a download. It shows **Resume** when Oort detects that the game is running.

![An invented game, Play button (picture in French)](../../media/mac/game-play.fr.webp)

## Come back
<!-- step back code 7b5fad9f:docs/how-it-works/flows.md 7b5fad9f:PLAYER-GUIDE.md -->
When you quit a Switch game, Oort comes to the front unless you’re in another app or another library game is running. The same applies to a Steam game launched from Oort. If **Home** opens a menu in your built game, use it to return to Oort without closing the game.

<!-- missing session-card: The session card, with an invented game. -->

## Say who holds a controller
<!-- step who checked d822c152:apps/mac/Tests/CatalogAppChecks/run_controller_question.py d822c152:core/OortLibrary/Players/ControllerWelcome.swift -->
From the second controller on, Oort asks **Who is playing with this controller?** when you turn one on. Choose a profile, **New profile** or **Guest**; the number under a name is the one that player will have. Choose yourself to change controllers, or **Later** to change nothing.

<!-- missing who-is-playing: The question « Who is playing with this controller? », with invented profiles. -->

## Play together
<!-- step together checked d822c152:apps/mac/Tests/CatalogAppChecks/run_players_screen.py d822c152:apps/mac/OortMac/Views/Players/PlayersScreen.swift -->
Turn on a controller to add a player, up to eight. **Players** shows who plays with each one; choose a card to change its player.

![The Players screen](../../media/mac/players.en.webp)

## Start a Switch game together
<!-- step press-first code d822c152:engines/nxnative/NxnativeAdapter/Launch/PlayersLaunch.swift d822c152:apps/mac/OortMac/Views/Launch/PlayersBeforePlayCard.swift -->
With two players or more, **Who plays…?** opens before the game and asks player 1 to press a button first in the game. In the game, the first to press is player 1, even if Oort shows another number. We read this in the engine’s code and have not tried it in a game.

<!-- missing who-plays: The card « Who plays…? » before an invented Switch game, with two players. -->

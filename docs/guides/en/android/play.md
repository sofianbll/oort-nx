---
title: Play and come back
system: android
topic: play
order: 4
minutes: 2
tried: Tried in an emulator (Android 10, 14 and 16) with invented games. Never on a real phone.
captures: game, in-game, game-bottom
---

## Start
<!-- step play checked 2db1c5ac:android/tools/emulator_check.py 2db1c5ac:android/app/src/main/kotlin/io/github/sofianbll/oortnx/core/GameLauncher.kt -->
Tap **Play**. Android opens the game’s app.

![An invented game’s page](../../media/android/game.en.webp)

## While playing
<!-- step in-game code 2db1c5ac:android/app/src/main/res/values/strings.xml 2db1c5ac:android/README.md -->
The **Back** gesture, or the controller’s **Menu** button, opens the game’s pause menu. Its settings and saves are there.

![An invented game](../../media/android/in-game.en.webp)

## Come back
<!-- step back checked 2db1c5ac:android/tools/emulator_check.py 2db1c5ac:android/app/src/main/kotlin/io/github/sofianbll/oortnx/core/LastStart.kt -->
Quit the game or switch back to Oort from recent apps. Oort shows when you last launched the game from Oort and does not track play time.

![The bottom of a game’s page](../../media/android/game-bottom.en.webp)

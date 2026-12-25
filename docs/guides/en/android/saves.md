---
title: Saves
system: android
topic: saves
order: 7
minutes: 2
tried: Tried in an emulator (Android 10, 14 and 16) with invented games. Never on a real phone.
captures: which-games, game-bottom
---

## They stay in the game
<!-- step where code 2db1c5ac:android/README.md 2db1c5ac:android/app/src/main/res/values/strings.xml -->
Saves stay in the game’s files. Oort cannot read or copy them.

![The Which games Oort finds page](../../media/android/which-games.en.webp)

## Export before uninstalling
<!-- step export code 2db1c5ac:android/app/src/main/res/values/strings.xml -->
In the game’s pause menu, choose **Game › Export save** (these labels are in English). Copy `Android/data/<the game’s package>/files/saves` to a computer: uninstalling the game deletes the save and its export. Keep the game unless you have checked that copy; we have not tried this with a real game.

![The bottom of a game’s page](../../media/android/game-bottom.en.webp)

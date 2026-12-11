---
title: Uninstall
system: android
topic: uninstall
order: 9
minutes: 1
tried: Tried in an emulator (Android 10, 14 and 16) with invented games. Never on a real phone.
captures: app-info, game-bottom
---

## Remove Oort
<!-- step oort code 2db1c5ac:android/app/src/main/AndroidManifest.xml -->
Long press the icon, then uninstall. Your games stay, only Oort’s settings go.

![Android’s page for the app](../../media/android/app-info.en.webp)

## Remove a game
<!-- step game code 2db1c5ac:android/app/src/main/kotlin/io/github/sofianbll/oortnx/core/GameLauncher.kt 2db1c5ac:android/app/src/main/res/values/strings.xml -->
[Export its save first](saves.md), then copy the export to a computer: it is deleted with the game. Then, on its page, **Uninstall** opens its Android page.

![The bottom of a game’s page](../../media/android/game-bottom.en.webp)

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
On Oort’s app info page in Android settings, tap **Uninstall**. Your games stay, but Oort loses its local data, including your favourites and launch dates.

![Android’s page for the app](../../media/android/app-info.en.webp)

## Remove a game
<!-- step game code 2db1c5ac:android/app/src/main/kotlin/io/github/sofianbll/oortnx/core/GameLauncher.kt 2db1c5ac:android/app/src/main/res/values/strings.xml -->
[Export your save first and check the copy on your computer](saves.md): uninstalling deletes the save and its export. On the game’s page in Oort, tap **Uninstall** to open its Android app info. On that page, tap **Uninstall**.

![The bottom of a game’s page](../../media/android/game-bottom.en.webp)

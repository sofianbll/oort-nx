---
title: Add an nx2android game
system: android
topic: add-nx2android
order: 3
minutes: 3
tried: Tried in an emulator (Android 10, 14 and 16) with invented games. Never on a real phone.
captures: which-games, missing:game-apk, library
---

## Build the game’s app
<!-- step port elsewhere https://github.com/shirai91/nx2android -->
On a computer, [nx2android](https://github.com/shirai91/nx2android) turns your own game into an Android app. Oort does not build the app. We have not tried this with a real game.

![The Which games Oort finds page](../../media/android/which-games.en.webp)

## Install the game’s app
<!-- step install code 2db1c5ac:android/app/src/main/kotlin/io/github/sofianbll/oortnx/core/GameScanner.kt 2db1c5ac:android/tools/emulator_check.py -->
Follow nx2android’s instructions to install the APK and game data. Oort detects launchable apps whose package name starts with `org.nx2a.`.

<!-- missing game-apk: Android while an invented game installs. -->

## Come back to Oort
<!-- step found checked 2db1c5ac:android/tools/emulator_check.py -->
Oort refreshes the list when you return. It shows the game’s icon or a letter if it cannot read the icon. If the game does not appear, tap **Settings › Refresh library**.

![The library with invented games](../../media/android/library.en.webp)

---
title: Add an nx2android game
system: android
topic: add-nx2android
order: 3
version: 0.1.0-alpha.1
minutes: 3
tried: Tried in an emulator (Android 10, 14 and 16) with invented games. Never on a real phone.
captures: which-games, missing:game-apk, library
---

## Make the game’s app
<!-- step port elsewhere https://github.com/shirai91/nx2android -->
On a computer, [nx2android](https://github.com/shirai91/nx2android) turns your own game into an Android app. Oort takes no part, and we have not tried a real game.

![The Which games Oort finds page](../../media/android/which-games.en.webp)

## Install the game’s app
<!-- step install code 2db1c5ac:android/app/src/main/kotlin/io/github/sofianbll/oortnx/core/GameScanner.kt 2db1c5ac:android/tools/emulator_check.py -->
Like any APK. Oort keeps the apps whose package starts with `org.nx2a.`.

<!-- missing game-apk: Android while an invented game installs. -->

## Come back to Oort
<!-- step found checked 2db1c5ac:android/tools/emulator_check.py -->
The game appears by itself, with its icon. Otherwise, open **Settings** and tap **Refresh library**.

![The library with invented games](../../media/android/library.en.webp)

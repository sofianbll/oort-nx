---
title: Troubleshooting
system: android
topic: troubleshooting
order: 10
minutes: 3
tried: Tried in an emulator (Android 10, 14 and 16) with invented games. Never on a real phone.
captures: which-games, game, pad-test, settings
---

## A game does not appear
<!-- step missing checked 2db1c5ac:android/tools/emulator_check.py 2db1c5ac:android/app/src/main/kotlin/io/github/sofianbll/oortnx/core/GameScanner.kt -->
Tap **Settings › Refresh library**. If the game is still missing, open **Settings › Which games Oort finds**. Oort detects launchable apps whose package name starts with `org.nx2a.`.

![The Which games Oort finds page](../../media/android/which-games.en.webp)

## A game does not start
<!-- step start code 2db1c5ac:android/app/src/main/res/values/strings.xml 2db1c5ac:android/app/src/main/kotlin/io/github/sofianbll/oortnx/core/GameLauncher.kt -->
Start it from the Android launcher. If it still does not start, the problem also occurs without Oort.

![An invented game’s page](../../media/android/game.en.webp)

## The controller does not respond as expected
<!-- step pad checked 2db1c5ac:android/tools/emulator_check.py -->
Open **Controllers › Try the buttons**. If A and B are reversed on a Switch-layout controller Android does not recognise, turn on **Controllers › Swap A and B**.

![The controller diagram on the button test screen](../../media/android/pad-test.en.webp)

## Tell us
<!-- step report code 2db1c5ac:SECURITY.md 2db1c5ac:CONTRIBUTING.md -->
[Report the problem](https://github.com/sofianbll/oort-nx/issues/new/choose) and include your device model and the versions of Android and Oort. Do not attach any game, key or save.

![The Settings page](../../media/android/settings.en.webp)

---
title: What Oort reads, writes and sends
system: android
topic: data
order: 11
minutes: 2
tried: Tried in an emulator (Android 10, 14 and 16) with invented games. Never on a real phone.
captures: which-games, settings, app-info
---

## Reads
<!-- step reads code 2db1c5ac:android/app/src/main/kotlin/io/github/sofianbll/oortnx/core/GameScanner.kt 2db1c5ac:android/app/src/main/AndroidManifest.xml -->
Oort reads the list of launchable apps and keeps those whose package name starts with `org.nx2a.`.

![The Which games Oort finds page](../../media/android/which-games.en.webp)

## Writes
<!-- step writes code 2db1c5ac:android/app/src/main/kotlin/io/github/sofianbll/oortnx/core/Prefs.kt -->
Oort stores its settings, your favourites and the date and time each game was last launched from Oort. It writes nothing to your games.

![The Settings page](../../media/android/settings.en.webp)

## Sends
<!-- step sends checked 2db1c5ac:android/app/src/main/AndroidManifest.xml 2db1c5ac:android/tools/emulator_check.py -->
Nothing. The app requests no Android permissions, including network access. If you tap a link in **Credits**, it opens in your browser.

![Android’s app info page with no permissions listed](../../media/android/app-info.en.webp)
